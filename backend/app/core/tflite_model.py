"""Local TFLite inference service for TiramSehat unified YOLOv8n + MobileNetV2 v8.8.1 model."""
from __future__ import annotations

import asyncio
import io
import logging
import threading
from pathlib import Path
from typing import Any

import numpy as np
from PIL import Image, ImageOps
from pydantic import BaseModel

from app.core.config import settings

logger = logging.getLogger(__name__)

_MODEL_DIR = Path(__file__).resolve().parents[2] / "model"
DEFAULT_MODEL_PATH = _MODEL_DIR / "tiramsehat_unified_yolo_mobilenetv2.tflite"
DEFAULT_LABELS: tuple[str, ...] = ("blackmold", "greenmold", "healthy")

# Layer 2 — Unified Gate v8.8.1 (Fusi Bentuk YOLO + Auxiliary Texture Head)
_UNIFIED_MAIN_BAGLOG_MIN = 0.22
_CLOSEUP_BAGLOG_MIN = 0.14
_CLOSEUP_MOLD_TOP1_MIN = 0.65
_CLOSEUP_MOLD_MARGIN_MIN = 0.35
_CLOSEUP_MOLD_SUM_MIN = 0.80
_CLOSEUP_MOLD_SUM_MARGIN_MIN = 0.25
_CLOSEUP_HEALTHY_TOP1_MIN = 0.82
_CLOSEUP_HEALTHY_MARGIN_MIN = 0.60

# Layer 1 — Physical Surface Guard (Saturation-Aware Color + Neon-Green + Grain)
_MAX_ALIEN_COLOR_RATIO = 0.15
_MAX_NEON_GREEN_RATIO = 0.06
_MIN_GRAIN_SCORE = 2.60

# Layer 3 — Diagnosis Confidence Gate (termasuk Opsi A dominasi jamur)
_DIAG_MAX_CONF_MIN = 0.48
_DIAG_MARGIN_MIN = 0.25
_DIAG_MOLD_CONF_MIN = 0.50
_DIAG_MOLD_SUM_CONF_MIN = 0.60
_DIAG_MOLD_CONF_MARGIN_MIN = 0.14
_DIAG_MOLD_SUM_MIN = 0.65
_DIAG_MOLD_SUM_MARGIN_MIN = 0.20
_DIAG_MOLD_DOM_SUM_MIN = 0.72
_DIAG_MOLD_DOM_VS_HEALTHY_MIN = 0.45
_DIAG_MOLD_DOM_MARGIN_MIN = 0.10


class PredictionResult(BaseModel):
    """Normalized ML classification & 4-layer Unified Gate v8.8.1 validation result."""

    label: str
    confidence: float
    probabilities: dict[str, float] = {}
    model_version: str = settings.ML_MODEL_VERSION
    color_ok: bool = True
    grain_ok: bool = True
    grain_score: float | None = None
    is_baglog: bool = True
    is_valid: bool = True
    baglog_confidence: float | None = None
    status: str | None = None


_interpreter: Any = None
_input_details: dict[str, Any] | None = None
_output_details: dict[str, Any] | None = None
_model_lock = threading.Lock()


def _import_interpreter_class() -> Any:
    """Import TFLite Interpreter from ai-edge-litert, tflite-runtime, or tensorflow."""
    try:
        from ai_edge_litert.interpreter import Interpreter

        return Interpreter
    except ImportError:
        pass

    try:
        from tflite_runtime.interpreter import Interpreter

        return Interpreter
    except ImportError:
        pass

    from tensorflow.lite.python.interpreter import Interpreter

    return Interpreter


def resolve_model_path() -> Path:
    """Return configured TFLite model path or the repository default."""
    configured = (settings.ML_MODEL_PATH or "").strip()
    if configured:
        return Path(configured)
    return DEFAULT_MODEL_PATH


def is_model_loaded() -> bool:
    """Return True when the TFLite interpreter has been initialized."""
    return _interpreter is not None


def load_model() -> bool:
    """Load the TFLite model and allocate tensors once (thread-safe)."""
    global _interpreter, _input_details, _output_details

    with _model_lock:
        if _interpreter is not None:
            return True

        model_path = resolve_model_path()
        if not model_path.exists():
            logger.warning("TFLite model file not found at %s", model_path)
            return False

        try:
            interpreter_cls = _import_interpreter_class()
            interpreter = interpreter_cls(model_path=str(model_path))
            interpreter.allocate_tensors()
            input_details = interpreter.get_input_details()
            output_details = interpreter.get_output_details()
            if not input_details or not output_details:
                logger.warning("Invalid TFLite model details in %s", model_path)
                return False

            _interpreter = interpreter
            _input_details = input_details[0]
            _output_details = output_details[0]
            logger.info(
                "TFLite model loaded from %s (input=%s %s, output=%s %s)",
                model_path,
                _input_details["shape"],
                _input_details["dtype"],
                _output_details["shape"],
                _output_details["dtype"],
            )
            return True
        except Exception as exc:
            logger.warning("Failed to load TFLite model from %s: %s", model_path, exc)
            _interpreter = None
            _input_details = None
            _output_details = None
            return False


def _center_roi_float32(sq_rgb: np.ndarray) -> np.ndarray | None:
    """Extract the centered 50% patch as float32 without extra copies on empty inputs."""
    if sq_rgb.ndim < 3 or sq_rgb.shape[0] < 4 or sq_rgb.shape[1] < 4:
        return None
    h, w = sq_rgb.shape[:2]
    patch = sq_rgb[h // 4 : (3 * h) // 4, w // 4 : (3 * w) // 4]
    if patch.size == 0:
        return None
    return patch.astype(np.float32)


def _compute_color_guard_ratios(sq_rgb: np.ndarray) -> tuple[float, float]:
    """Compute saturation-aware alien color ratio and neon-green plastic ratio."""
    patch = _center_roi_float32(sq_rgb)
    if patch is None:
        return 0.0, 0.0

    r = patch[:, :, 0]
    g = patch[:, :, 1]
    b = patch[:, :, 2]

    cmax = np.maximum(np.maximum(r, g), b)
    cmin = np.minimum(np.minimum(r, g), b)
    sat = np.where(cmax > 0.0, (cmax - cmin) / np.maximum(cmax, 1e-6), 0.0)

    is_blue_cyan = ((b - r) > 30.0) & ((b - g) > 15.0) & (sat >= 0.35)
    is_bright_red_pink = (r > 150.0) & ((r - g) > 55.0) & (b > 70.0) & (sat >= 0.35)
    is_vivid_red_orange = (
        (r > 170.0) & ((r - g) > 80.0) & ((r - b) > 95.0) & (sat >= 0.50)
    )
    is_neon_green = (g > 150.0) & ((g - r) > 55.0) & ((g - b) > 55.0) & (sat >= 0.65)

    alien_mask = (
        is_blue_cyan | is_bright_red_pink | is_vivid_red_orange | is_neon_green
    )
    return float(np.mean(alien_mask)), float(np.mean(is_neon_green))


def is_plausible_baglog_color(sq416_rgb: np.ndarray) -> bool:
    """Layer 1A Color Guard: reject >15% alien colors or >6% neon-green in center 50%."""
    alien_ratio, neon_green_ratio = _compute_color_guard_ratios(sq416_rgb)
    return (
        alien_ratio <= _MAX_ALIEN_COLOR_RATIO
        and neon_green_ratio <= _MAX_NEON_GREEN_RATIO
    )


def compute_micro_texture_grain(sq416_rgb: np.ndarray) -> float:
    """Compute center-50% first-order luminance gradient (sawdust micro-texture grain)."""
    patch = _center_roi_float32(sq416_rgb)
    if patch is None or patch.shape[0] < 2 or patch.shape[1] < 2:
        return 0.0

    gray = 0.299 * patch[:, :, 0] + 0.587 * patch[:, :, 1] + 0.114 * patch[:, :, 2]
    gx = float(np.mean(np.abs(gray[:, 1:] - gray[:, :-1])))
    gy = float(np.mean(np.abs(gray[1:, :] - gray[:-1, :])))
    return 0.5 * (gx + gy)


def has_plausible_baglog_grain(sq416_rgb: np.ndarray) -> bool:
    """Layer 1B Grain Guard: reject smooth/blank/synthetic flat surfaces (grain < 2.60)."""
    return compute_micro_texture_grain(sq416_rgb) >= _MIN_GRAIN_SCORE


def _build_physical_rejection_reason(
    alien_ratio: float,
    neon_green_ratio: float,
    grain_score: float,
) -> str | None:
    """Return a concise Layer 1 rejection detail matching notebook v8.8.1 priority."""
    if neon_green_ratio > _MAX_NEON_GREEN_RATIO:
        return (
            f"Warna hijau neon/plastik terdeteksi ({neon_green_ratio * 100:.1f}%)"
        )
    if alien_ratio > _MAX_ALIEN_COLOR_RATIO:
        return f"Warna dominan tidak sesuai karakter baglog ({alien_ratio * 100:.1f}%)"
    if grain_score < _MIN_GRAIN_SCORE:
        return (
            "Permukaan terlalu halus/polos tanpa tekstur serbuk kayu "
            f"(grain {grain_score:.2f} < {_MIN_GRAIN_SCORE:.1f})"
        )
    return None


def evaluate_dual_gate(
    raw_output: list[float] | np.ndarray,
    *,
    color_ok: bool = True,
    grain_ok: bool = True,
    grain_score: float | None = None,
    rejection_reason: str | None = None,
) -> PredictionResult:
    """Apply v8.8.1 4-layer filter (Color + Neon-Green + Grain + Unified + Diagnosis Gate)."""
    values = [float(v) for v in raw_output]

    if len(values) >= 4:
        probs = [max(0.0, min(1.0, values[i])) for i in range(3)]
        baglog_conf = max(0.0, min(1.0, values[3]))

        best_idx = max(range(3), key=lambda i: probs[i])
        sorted_probs = sorted(probs, reverse=True)
        top1 = sorted_probs[0]
        margin = sorted_probs[0] - sorted_probs[1]
        total_mold = probs[0] + probs[1]

        pass_main = baglog_conf >= _UNIFIED_MAIN_BAGLOG_MIN
        pass_closeup = (baglog_conf >= _CLOSEUP_BAGLOG_MIN) and (
            (
                best_idx != 2
                and top1 >= _CLOSEUP_MOLD_TOP1_MIN
                and margin >= _CLOSEUP_MOLD_MARGIN_MIN
            )
            or (
                best_idx != 2
                and total_mold >= _CLOSEUP_MOLD_SUM_MIN
                and margin >= _CLOSEUP_MOLD_SUM_MARGIN_MIN
            )
            or (
                best_idx == 2
                and top1 >= _CLOSEUP_HEALTHY_TOP1_MIN
                and margin >= _CLOSEUP_HEALTHY_MARGIN_MIN
            )
        )

        surface_ok = bool(color_ok) and bool(grain_ok)
        is_baglog = surface_ok and (pass_main or pass_closeup)

        probabilities = {
            lbl: round(float(probs[i]), 6)
            for i, lbl in enumerate(DEFAULT_LABELS)
        }
        rounded_grain = round(float(grain_score), 4) if grain_score is not None else None

        if not is_baglog:
            if rejection_reason:
                status = f"Bukan Baglog — {rejection_reason}"
            elif not color_ok:
                status = "Bukan Baglog — Warna dominan bukan karakter baglog jamur tiram"
            elif not grain_ok:
                status = (
                    "Bukan Baglog — Permukaan terlalu halus/polos "
                    "tanpa tekstur serbuk kayu"
                )
            else:
                status = "Bukan Baglog — Arahkan kamera ke baglog jamur tiram"
            return PredictionResult(
                label="non_baglog",
                confidence=baglog_conf,
                probabilities=probabilities,
                model_version=settings.ML_MODEL_VERSION,
                color_ok=bool(color_ok),
                grain_ok=bool(grain_ok),
                grain_score=rounded_grain,
                is_baglog=False,
                is_valid=False,
                baglog_confidence=round(baglog_conf, 6),
                status=status,
            )

        max_conf = probs[best_idx]
        is_valid = (
            (max_conf >= _DIAG_MAX_CONF_MIN and margin >= _DIAG_MARGIN_MIN)
            or (
                best_idx != 2
                and max_conf >= _DIAG_MOLD_CONF_MIN
                and total_mold >= _DIAG_MOLD_SUM_CONF_MIN
                and margin >= _DIAG_MOLD_CONF_MARGIN_MIN
            )
            or (
                best_idx != 2
                and total_mold >= _DIAG_MOLD_SUM_MIN
                and margin >= _DIAG_MOLD_SUM_MARGIN_MIN
            )
            or (
                best_idx != 2
                and total_mold >= _DIAG_MOLD_DOM_SUM_MIN
                and (total_mold - probs[2]) >= _DIAG_MOLD_DOM_VS_HEALTHY_MIN
                and margin >= _DIAG_MOLD_DOM_MARGIN_MIN
            )
        )

        best_label = DEFAULT_LABELS[best_idx]
        return PredictionResult(
            label=best_label,
            confidence=max_conf,
            probabilities=probabilities,
            model_version=settings.ML_MODEL_VERSION,
            color_ok=True,
            grain_ok=True,
            grain_score=rounded_grain,
            is_baglog=True,
            is_valid=is_valid,
            baglog_confidence=round(baglog_conf, 6),
            status=(
                best_label
                if is_valid
                else "Tidak Yakin / Perlu Cek Manual"
            ),
        )

    # Legacy 3-class fallback
    probs_arr = np.asarray(values, dtype=np.float32)
    if float(np.min(probs_arr)) < 0.0 or float(np.sum(probs_arr)) > 1.5:
        shifted = probs_arr - np.max(probs_arr)
        exp_probs = np.exp(shifted)
        probs_arr = exp_probs / np.sum(exp_probs)

    idx = int(np.argmax(probs_arr))
    label = DEFAULT_LABELS[idx] if idx < len(DEFAULT_LABELS) else f"class_{idx}"
    confidence = max(0.0, min(1.0, float(probs_arr[idx])))
    probabilities = {
        lbl: round(float(probs_arr[i]), 6)
        for i, lbl in enumerate(DEFAULT_LABELS)
        if i < len(probs_arr)
    }

    return PredictionResult(
        label=label,
        confidence=confidence,
        probabilities=probabilities,
        model_version=settings.ML_MODEL_VERSION,
        is_baglog=True,
        is_valid=True,
        baglog_confidence=None,
        status=label,
    )


def _center_square_crop(img: Image.Image) -> Image.Image:
    """Crop the largest centered square preserving aspect ratio."""
    width, height = img.size
    size = min(width, height)
    left = (width - size) // 2
    top = (height - size) // 2
    return img.crop((left, top, left + size, top + size))


def predict_image_bytes(image_bytes: bytes) -> PredictionResult:
    """Run synchronous TFLite inference on raw image bytes."""
    if _interpreter is None:
        load_model()
    if _interpreter is None or _input_details is None or _output_details is None:
        raise RuntimeError("Model TFLite belum tersedia di server")

    img = Image.open(io.BytesIO(image_bytes))
    img = ImageOps.exif_transpose(img).convert("RGB")
    cropped = _center_square_crop(img)

    shape = _input_details["shape"]
    height = int(shape[1]) if len(shape) >= 3 and int(shape[1]) > 0 else 416
    width = int(shape[2]) if len(shape) >= 3 and int(shape[2]) > 0 else 416
    resized = cropped.resize((width, height), Image.Resampling.BILINEAR)

    # Model v8.8.1 menerapkan rescaling secara internal pada piksel RGB [0.0..255.0].
    if _input_details["dtype"] == np.uint8:
        arr = np.asarray(resized, dtype=np.uint8)
    else:
        arr = np.asarray(resized, dtype=np.float32)

    tensor = np.expand_dims(arr, axis=0)

    with _model_lock:
        _interpreter.set_tensor(_input_details["index"], tensor)
        _interpreter.invoke()
        output_tensor = _interpreter.get_tensor(_output_details["index"])

    raw = np.asarray(output_tensor[0])
    if _output_details["dtype"] in (np.uint8, np.int8):
        scale, zero_point = _output_details["quantization"]
        dequantized = (raw.astype(np.float32) - zero_point) * scale
    else:
        dequantized = raw.astype(np.float32)

    alien_ratio, neon_green_ratio = _compute_color_guard_ratios(arr)
    color_ok = (
        alien_ratio <= _MAX_ALIEN_COLOR_RATIO
        and neon_green_ratio <= _MAX_NEON_GREEN_RATIO
    )
    grain_score = compute_micro_texture_grain(arr)
    grain_ok = grain_score >= _MIN_GRAIN_SCORE
    rejection_reason = _build_physical_rejection_reason(
        alien_ratio, neon_green_ratio, grain_score
    )
    return evaluate_dual_gate(
        dequantized,
        color_ok=color_ok,
        grain_ok=grain_ok,
        grain_score=grain_score,
        rejection_reason=rejection_reason,
    )


async def predict_image_bytes_async(image_bytes: bytes) -> PredictionResult:
    """Run TFLite inference off the asyncio event loop."""
    return await asyncio.to_thread(predict_image_bytes, image_bytes)
