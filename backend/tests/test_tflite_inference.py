"""Unit tests for local TFLite model loading, inference, and predict service."""
from __future__ import annotations

import asyncio
import io
from pathlib import Path
import unittest
from unittest.mock import AsyncMock, patch

import numpy as np
from PIL import Image

from app.core.config import settings
from app.core.exceptions import AppException
from app.core.tflite_model import (
    DEFAULT_LABELS,
    PredictionResult,
    compute_micro_texture_grain,
    evaluate_dual_gate,
    has_plausible_baglog_grain,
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
        self.assertEqual(settings.ML_MODEL_VERSION, "unified-yolo-mobilenetv2-v8.8.1")
        loaded = load_model()
        self.assertTrue(loaded)
        self.assertTrue(is_model_loaded())

    def test_predict_image_bytes_returns_valid_probabilities(self) -> None:
        result = predict_image_bytes(_make_sample_jpeg())
        self.assertIn(result.label, (*DEFAULT_LABELS, "non_baglog"))
        self.assertEqual(result.model_version, "unified-yolo-mobilenetv2-v8.8.1")
        self.assertGreaterEqual(result.confidence, 0.0)
        self.assertLessEqual(result.confidence, 1.0)
        self.assertEqual(set(result.probabilities.keys()), set(DEFAULT_LABELS))
        self.assertAlmostEqual(sum(result.probabilities.values()), 1.0, places=3)
        self.assertFalse(result.is_baglog)
        self.assertFalse(result.grain_ok)
        self.assertIsNotNone(result.grain_score)
        self.assertLess(result.grain_score or 0.0, 2.60)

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


    def test_predict_real_notebook_baglog_samples_if_available(self) -> None:
        notebook_dir = Path(__file__).resolve().parents[1] / "notebook"
        samples = [
            ("gm3.jpg", "greenmold"),
            ("up-baglog.png", "greenmold"),
            ("gm_baglog_asli.png", "greenmold"),
        ]
        for filename, expected_label in samples:
            sample_path = notebook_dir / filename
            if not sample_path.exists():
                continue
            with self.subTest(sample=filename):
                result = predict_image_bytes(sample_path.read_bytes())
                self.assertTrue(result.color_ok)
                self.assertTrue(result.grain_ok)
                self.assertTrue(result.is_baglog)
                self.assertTrue(result.is_valid)
                self.assertEqual(result.label, expected_label)


class DualGateLogicTests(unittest.TestCase):
    def test_color_guard_rejects_alien_and_neon_green_but_keeps_baglog(self) -> None:
        ektp_blue = np.zeros((416, 416, 3), dtype=np.uint8)
        ektp_blue[:, :] = (40, 150, 220)
        self.assertFalse(is_plausible_baglog_color(ektp_blue))

        bright_pink = np.zeros((416, 416, 3), dtype=np.uint8)
        bright_pink[:, :] = (210, 90, 110)
        self.assertFalse(is_plausible_baglog_color(bright_pink))

        vivid_red_orange = np.zeros((416, 416, 3), dtype=np.uint8)
        vivid_red_orange[:, :] = (230, 75, 45)
        self.assertFalse(is_plausible_baglog_color(vivid_red_orange))

        neon_green_bucket = np.zeros((416, 416, 3), dtype=np.uint8)
        neon_green_bucket[:, :] = (40, 205, 55)
        self.assertFalse(is_plausible_baglog_color(neon_green_bucket))

        warm_sawdust = np.zeros((416, 416, 3), dtype=np.uint8)
        warm_sawdust[:, :] = (235, 200, 145)
        self.assertTrue(is_plausible_baglog_color(warm_sawdust))

        early_dark_sawdust = np.zeros((416, 416, 3), dtype=np.uint8)
        early_dark_sawdust[:, :] = (95, 72, 52)
        self.assertTrue(is_plausible_baglog_color(early_dark_sawdust))

        white_baglog = np.zeros((416, 416, 3), dtype=np.uint8)
        white_baglog[:, :] = (225, 222, 215)
        self.assertTrue(is_plausible_baglog_color(white_baglog))

        natural_trichoderma = np.zeros((416, 416, 3), dtype=np.uint8)
        natural_trichoderma[:, :] = (88, 128, 102)
        self.assertTrue(is_plausible_baglog_color(natural_trichoderma))

    def test_grain_guard_rejects_smooth_surface_and_accepts_textured_surface(self) -> None:
        smooth_panel = np.full((416, 416, 3), fill_value=180, dtype=np.uint8)
        self.assertEqual(compute_micro_texture_grain(smooth_panel), 0.0)
        self.assertFalse(has_plausible_baglog_grain(smooth_panel))

        sawdust_texture = np.full((416, 416, 3), fill_value=135, dtype=np.uint8)
        sawdust_texture[::2, ::2] = 152
        sawdust_texture[1::2, 1::2] = 118
        self.assertGreaterEqual(compute_micro_texture_grain(sawdust_texture), 2.60)
        self.assertTrue(has_plausible_baglog_grain(sawdust_texture))

    def test_layer2_unified_gate_rejects_non_baglog_and_accepts_main_or_closeup(self) -> None:
        # Layer 1 color/grain rejection selalu menghasilkan non_baglog
        color_rej = evaluate_dual_gate([0.10, 0.80, 0.10, 0.34], color_ok=False, grain_ok=True)
        self.assertFalse(color_rej.is_baglog)
        self.assertFalse(color_rej.is_valid)
        self.assertEqual(color_rej.label, "non_baglog")

        grain_rej = evaluate_dual_gate(
            [0.01, 0.02, 0.97, 0.45],
            color_ok=True,
            grain_ok=False,
            grain_score=2.24,
        )
        self.assertFalse(grain_rej.is_baglog)
        self.assertFalse(grain_rej.grain_ok)
        self.assertEqual(grain_rej.label, "non_baglog")

        # Skor baglog < 0.14 ditolak meski probabilitas kelas tinggi
        low_conf = evaluate_dual_gate([0.92, 0.04, 0.04, 0.10], color_ok=True, grain_ok=True)
        self.assertFalse(low_conf.is_baglog)
        self.assertEqual(low_conf.label, "non_baglog")

        # Skor di antara [0.14, 0.22) dengan margin rendah tidak lolos Close-Up Gate
        weak_closeup = evaluate_dual_gate([0.25, 0.50, 0.25, 0.16], color_ok=True, grain_ok=True)
        self.assertFalse(weak_closeup.is_baglog)

        # Close-Up Healthy (pola healthy-4.jpeg: bg=0.209, hl=0.999)
        closeup_healthy = evaluate_dual_gate([0.001, 0.001, 0.998, 0.209], color_ok=True, grain_ok=True)
        self.assertTrue(closeup_healthy.is_baglog)
        self.assertTrue(closeup_healthy.is_valid)
        self.assertEqual(closeup_healthy.label, "healthy")

        # Close-Up Mold top1 >= 0.65 & margin >= 0.35 (bg=0.16 >= 0.14)
        closeup_mold = evaluate_dual_gate([0.08, 0.78, 0.14, 0.16], color_ok=True, grain_ok=True)
        self.assertTrue(closeup_mold.is_baglog)
        self.assertTrue(closeup_mold.is_valid)
        self.assertEqual(closeup_mold.label, "greenmold")

        # Main Unified Gate >= 0.22 lolos tanpa syarat close-up ketat
        main_gate_gm = evaluate_dual_gate([0.05, 0.60, 0.35, 0.24], color_ok=True, grain_ok=True)
        self.assertTrue(main_gate_gm.is_baglog)
        self.assertTrue(main_gate_gm.is_valid)
        self.assertEqual(main_gate_gm.label, "greenmold")

    def test_layer3_diagnosis_gate_with_opsi_a_and_uncertain_cases(self) -> None:
        # Rule 2 (best!=HL, top1>=0.50, total_mold>=0.60, margin>=0.14) -> pola 7.jpeg
        res_7 = evaluate_dual_gate([0.246, 0.500, 0.254, 0.793])
        self.assertTrue(res_7.is_baglog)
        self.assertTrue(res_7.is_valid)
        self.assertEqual(res_7.label, "greenmold")

        # Rule 3 (best!=HL, total_mold>=0.65, margin>=0.20) dengan max_conf < 0.50 & total_mold < 0.72
        res_rule3 = evaluate_dual_gate([0.215, 0.495, 0.290, 0.65])
        self.assertTrue(res_rule3.is_baglog)
        self.assertTrue(res_rule3.is_valid)
        self.assertEqual(res_rule3.label, "greenmold")

        # Opsi A (total_mold>=0.72, total_mold-HL>=0.45, margin>=0.10) -> pola blck3.jpg
        res_opsi_a = evaluate_dual_gate([0.3214, 0.4524, 0.2262, 0.8770])
        self.assertTrue(res_opsi_a.is_baglog)
        self.assertTrue(res_opsi_a.is_valid)
        self.assertEqual(res_opsi_a.label, "greenmold")

        # Kasus ambigu tetap menjadi Tidak Yakin / Perlu Cek Manual (10.jpeg, 9.jpeg, & healthy ragu)
        for ambiguous in (
            [0.206, 0.453, 0.341, 0.876],
            [0.066, 0.367, 0.567, 0.741],
            [0.24, 0.30, 0.46, 0.72],
        ):
            with self.subTest(ambiguous=ambiguous):
                res_unc = evaluate_dual_gate(ambiguous)
                self.assertTrue(res_unc.is_baglog)
                self.assertFalse(res_unc.is_valid)
                self.assertEqual(res_unc.status, "Tidak Yakin / Perlu Cek Manual")


if __name__ == "__main__":
    unittest.main()
