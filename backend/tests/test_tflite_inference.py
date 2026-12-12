"""Unit tests for local TFLite model loading, inference, and predict service."""
from __future__ import annotations

import asyncio
import io
import unittest
from unittest.mock import AsyncMock, patch

from PIL import Image

from app.core.exceptions import AppException
from app.core.tflite_model import (
    DEFAULT_LABELS,
    PredictionResult,
    evaluate_dual_gate,
    is_model_loaded,
    is_plausible_baglog_color,
    load_model,
    predict_image_bytes,
)
from app.modules.scans.router import router as scans_router
from app.modules.scans.service import predict_scan_image


def _make_sample_jpeg(color: tuple[int, int, int] = (230, 230, 230)) -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", (416, 416), color).save(buf, format="JPEG")
    return buf.getvalue()


class TfliteInferenceTests(unittest.TestCase):
    def test_load_model_succeeds(self) -> None:
        self.assertEqual(DEFAULT_LABELS, ("blackmold", "greenmold", "healthy"))
        loaded = load_model()
        self.assertTrue(loaded)
        self.assertTrue(is_model_loaded())

    def test_predict_image_bytes_returns_valid_probabilities(self) -> None:
        result = predict_image_bytes(_make_sample_jpeg())
        self.assertIn(result.label, (*DEFAULT_LABELS, "non_baglog"))
        self.assertGreaterEqual(result.confidence, 0.0)
        self.assertLessEqual(result.confidence, 1.0)
        self.assertEqual(set(result.probabilities.keys()), set(DEFAULT_LABELS))
        self.assertAlmostEqual(sum(result.probabilities.values()), 1.0, places=3)
        self.assertFalse(result.is_baglog)

    def test_predict_scan_image_returns_non_baglog_payload_for_blank_image(self) -> None:
        payload = asyncio.run(
            predict_scan_image(
                contents=_make_sample_jpeg(),
                filename="blank.jpg",
                content_type="image/jpeg",
            )
        )
        self.assertFalse(payload["is_baglog"])
        self.assertFalse(payload["is_valid"])
        self.assertEqual(payload["ml_label"], "non_baglog")
        self.assertIn("Bukan Baglog", payload["status"])

    def test_predict_scan_image_maps_disease_metadata(self) -> None:
        mock_disease = {
            "id": "d0000000-0000-0000-0000-000000000001",
            "name": "Baglog Sehat Produktif",
            "scientific_name": "Pleurotus ostreatus",
            "default_severity": "healthy",
            "is_healthy": True,
            "location_hint": "Seluruh Baglog",
        }
        mock_steps = [
            {
                "step_order": 1,
                "title": "Jaga Kelembapan Optimal",
                "description": "Pertahankan kelembapan 80-90%.",
            }
        ]
        mock_prediction = PredictionResult(
            label="healthy",
            confidence=0.92,
            probabilities={"blackmold": 0.03, "greenmold": 0.05, "healthy": 0.92},
            is_baglog=True,
            is_valid=True,
            baglog_confidence=0.88,
            status="healthy",
        )
        with (
            patch(
                "app.modules.scans.service.predict_image_bytes_async",
                new=AsyncMock(return_value=mock_prediction),
            ),
            patch(
                "app.modules.scans.service.diseases_repo.find_by_ml_label",
                new=AsyncMock(return_value=mock_disease),
            ),
            patch(
                "app.modules.scans.service.scan_steps_repo.get_disease_steps",
                new=AsyncMock(return_value=mock_steps),
            ),
        ):
            payload = asyncio.run(
                predict_scan_image(
                    contents=_make_sample_jpeg(),
                    filename="sample.jpg",
                    content_type="image/jpeg",
                )
            )

        self.assertTrue(payload["is_baglog"])
        self.assertTrue(payload["is_valid"])
        self.assertIn(payload["ml_label"], DEFAULT_LABELS)
        self.assertEqual(payload["disease_id"], mock_disease["id"])
        self.assertEqual(payload["diagnosis_name"], "Baglog Sehat Produktif")
        self.assertIsNotNone(payload["description"])
        self.assertEqual(payload["severity"], "healthy")
        self.assertIsNone(payload["infection_location"])
        self.assertGreaterEqual(len(payload["steps"]), 1)

    def test_predict_scan_image_fallback_metadata_for_all_classes(self) -> None:
        from app.modules.diseases.repository import _ML_LABEL_ALIASES
        from app.modules.scans.service import _FALLBACK_DISEASE_METADATA

        for key in ("blackmold", "greenmold", "healthy"):
            self.assertIn(key, _FALLBACK_DISEASE_METADATA)
            self.assertIn(key, _ML_LABEL_ALIASES)

        mock_prediction = PredictionResult(
            label="greenmold",
            confidence=0.87,
            probabilities={"blackmold": 0.08, "greenmold": 0.87, "healthy": 0.05},
            is_baglog=True,
            is_valid=True,
            baglog_confidence=0.79,
            status="greenmold",
        )
        with (
            patch(
                "app.modules.scans.service.predict_image_bytes_async",
                new=AsyncMock(return_value=mock_prediction),
            ),
            patch(
                "app.modules.scans.service.diseases_repo.find_by_ml_label",
                new=AsyncMock(return_value=None),
            ),
        ):
            payload = asyncio.run(
                predict_scan_image(
                    contents=_make_sample_jpeg(),
                    filename="sample.jpg",
                    content_type="image/jpeg",
                )
            )

        self.assertTrue(payload["is_baglog"])
        self.assertEqual(payload["ml_label"], "greenmold")
        self.assertIn(payload["diagnosis_name"], {"Black Mold", "Green Mold", "Baglog Sehat Produktif"})
        self.assertEqual(set(payload["probabilities"].keys()), set(DEFAULT_LABELS))

    def test_predict_scan_image_rejects_non_image_file(self) -> None:
        with self.assertRaises(AppException) as ctx:
            asyncio.run(
                predict_scan_image(
                    contents=b"not-an-image",
                    filename="notes.txt",
                    content_type="text/plain",
                )
            )
        self.assertEqual(ctx.exception.status_code, 400)
        self.assertEqual(ctx.exception.code, "VALIDATION_ERROR")

    def test_predict_route_registered_before_dynamic_scan_id(self) -> None:
        paths = [getattr(r, "path", "") for r in scans_router.routes]
        self.assertIn("/predict", paths)
        self.assertIn("/{scan_id}", paths)
        self.assertLess(paths.index("/predict"), paths.index("/{scan_id}"))


class DualGateLogicTests(unittest.TestCase):
    def test_color_guard_rejects_ektp_blue_and_bright_red_but_keeps_baglog(self) -> None:
        import numpy as np

        ektp_blue = np.zeros((416, 416, 3), dtype=np.uint8)
        ektp_blue[:, :] = (40, 150, 220)
        self.assertFalse(is_plausible_baglog_color(ektp_blue))

        bright_pink = np.zeros((416, 416, 3), dtype=np.uint8)
        bright_pink[:, :] = (210, 90, 110)
        self.assertFalse(is_plausible_baglog_color(bright_pink))

        rubik_yellow = np.zeros((416, 416, 3), dtype=np.uint8)
        rubik_yellow[:, :] = (205, 195, 30)
        self.assertFalse(is_plausible_baglog_color(rubik_yellow))

        warm_sawdust = np.zeros((416, 416, 3), dtype=np.uint8)
        warm_sawdust[:, :] = (235, 200, 145)
        self.assertTrue(is_plausible_baglog_color(warm_sawdust))

        white_baglog = np.zeros((416, 416, 3), dtype=np.uint8)
        white_baglog[:, :] = (225, 222, 215)
        self.assertTrue(is_plausible_baglog_color(white_baglog))

    def test_gate1_rejects_ektp_and_human_face_false_black_mold(self) -> None:
        # Kasus e-KTP: baglog_conf 0.05%, Black Mold 80.25% + color_ok False
        ektp_res = evaluate_dual_gate([0.8025, 0.10, 0.0975, 0.0005], color_ok=False)
        self.assertFalse(ektp_res.is_baglog)
        self.assertFalse(ektp_res.is_valid)
        self.assertEqual(ektp_res.label, "non_baglog")

        # Kasus wajah manusia (total_mold < 0.85): ditolak sebagai Bukan Baglog
        face_res = evaluate_dual_gate([0.7269, 0.10, 0.1731, 0.049], color_ok=True)
        self.assertFalse(face_res.is_baglog)
        self.assertFalse(face_res.is_valid)

        # Kasus borderline Black Mold close-up (3.3%, Black 73%, Green 25%) -> Perlu Cek Manual
        borderline_res = evaluate_dual_gate([0.7297, 0.2510, 0.0193, 0.033], color_ok=True)
        self.assertTrue(borderline_res.is_baglog)
        self.assertFalse(borderline_res.is_valid)
        self.assertEqual(borderline_res.status, "Tidak Yakin / Perlu Cek Manual")

        # Kasus kubus Rubik (baglog_conf 2.3%, Green Mold 63.3%, margin 0.319) -> ditolak
        rubik_color_res = evaluate_dual_gate([0.314, 0.633, 0.053, 0.023], color_ok=False)
        self.assertFalse(rubik_color_res.is_baglog)
        rubik_gate_res = evaluate_dual_gate([0.314, 0.633, 0.053, 0.023], color_ok=True)
        self.assertFalse(rubik_gate_res.is_baglog)

    def test_gate1_accepts_extreme_closeup_with_asymmetric_thresholds(self) -> None:
        # YOLO gate >= 0.11 meloloskan Green Mold 12.1%
        yolo_green = evaluate_dual_gate([0.2456, 0.5359, 0.2185, 0.121], color_ok=True)
        self.assertTrue(yolo_green.is_baglog)
        self.assertTrue(yolo_green.is_valid)
        self.assertEqual(yolo_green.label, "greenmold")

        # Green Mold close-up: baglog_conf 0.05 >= 0.02, top1 0.72 >= 0.68, margin 0.56 >= 0.38
        green_res = evaluate_dual_gate([0.16, 0.72, 0.12, 0.05], color_ok=True)
        self.assertTrue(green_res.is_baglog)
        self.assertTrue(green_res.is_valid)
        self.assertEqual(green_res.label, "greenmold")

        # Black Mold close-up nyata (3.3%, Black 81.4%, Healthy 9.9%, Green 8.8%, margin 0.715) -> valid
        black_res = evaluate_dual_gate([0.814, 0.088, 0.099, 0.033], color_ok=True)
        self.assertTrue(black_res.is_baglog)
        self.assertTrue(black_res.is_valid)
        self.assertEqual(black_res.label, "blackmold")

    def test_gate2_returns_uncertain_when_conf_and_mold_sum_low(self) -> None:
        res = evaluate_dual_gate([0.24, 0.30, 0.46, 0.72])
        self.assertTrue(res.is_baglog)
        self.assertFalse(res.is_valid)
        self.assertEqual(res.status, "Tidak Yakin / Perlu Cek Manual")

    def test_gate2_accepts_mold_when_total_mold_reaches_threshold(self) -> None:
        res = evaluate_dual_gate([0.42, 0.25, 0.33, 0.65])
        self.assertTrue(res.is_baglog)
        self.assertTrue(res.is_valid)
        self.assertEqual(res.label, "blackmold")


if __name__ == "__main__":
    unittest.main()
