"""Scan schemas."""
from __future__ import annotations

from datetime import datetime
from typing import Optional

from pydantic import BaseModel, Field, model_validator


class ScanStepIn(BaseModel):
    title: str
    description: str = ""


class ScanStepOut(BaseModel):
    step_order: int
    title: str
    description: str


class CreateScanRequest(BaseModel):
    # Lokasi: kumbung aktif + rak (angka) + baris (huruf A-Z) + kolom (angka).
    kumbung_id: str | None = None
    kumbung_code: str | None = None
    kumbung_no: int | None = Field(None, ge=1)
    rak_no: int | None = Field(None, ge=1)
    baris: str | None = Field(None, min_length=1, max_length=4)
    row_no: int | str = 1
    # Dipertahankan untuk kompatibilitas payload lama.
    rak_id: str | None = None
    column_no: int = Field(..., ge=1)
    batch_id: str | None = None
    disease_id: str | None = None
    diagnosis_name: str | None = None
    scientific_name: str | None = None
    ml_label: str | None = None
    model_version: str | None = None
    client_id: str | None = None
    confidence: float | None = Field(None, ge=0, le=100)
    severity: str = "treatable"
    infection_location: str | None = None
    scan_method: str = "camera"
    scanned_at: str
    image_public_id: str | None = None
    image_url: str | None = None
    image_version: int | None = None
    image_thumbnail_url: str | None = None
    status: str | None = None
    status_note: str | None = None
    status_tag: str | None = None
    steps: list[ScanStepIn] | None = None

    @model_validator(mode="after")
    def _require_location(self) -> "CreateScanRequest":
        has_kumbung = (
            self.kumbung_no is not None
            or bool((self.kumbung_code or "").strip())
            or bool((self.kumbung_id or "").strip())
        )
        has_parts = self.rak_no is not None and has_kumbung
        if not has_parts and not (self.rak_id or "").strip():
            raise ValueError(
                "Lokasi wajib diisi: kumbung + rak_no atau rak_id"
            )
        return self


class BatchSyncScanRequest(BaseModel):
    scans: list[CreateScanRequest]


class UpdateScanRequest(BaseModel):
    status: str | None = None
    status_note: str | None = None
    status_tag: str | None = None


class CreateActionRequest(BaseModel):
    action_type: str
    to_status: str | None = None
    note: str | None = None
    tag: str | None = None


class PredictScanOut(BaseModel):
    is_baglog: bool = True
    is_valid: bool = True
    status: str | None = None
    baglog_confidence: float | None = None
    ml_label: str
    disease_id: str | None = None
    diagnosis_name: str
    scientific_name: str | None = None
    description: str | None = None
    confidence: float
    probabilities: dict[str, float] = {}
    severity: str
    infection_location: str | None = None
    model_version: str
    steps: list[ScanStepOut] = []


class ScanOut(BaseModel):
    id: str
    code: str | None = None
    user_id: str
    baglog_id: str | None = None
    rak_id: str
    rak_code: str | None = None
    rak_no: int | str | None = None
    kumbung_code: str | None = None
    kumbung_no: int | str | None = None
    baris: str | None = None
    kolom: int | None = None
    row_no: int | None = None
    column_no: int
    location_code: str | None = None
    batch_id: str | None = None
    disease_id: str | None = None
    diagnosis_name: str | None = None
    scientific_name: str | None = None
    confidence: float | None = None
    infection_location: str | None = None
    severity: str
    scan_method: str
    image_url: str | None = None
    image_thumbnail_url: str | None = None
    status: str
    status_note: str | None = None
    status_tag: str | None = None
    scanned_at: str
    steps: list[ScanStepOut] = []


class ScanListQuery(BaseModel):
    status: str | None = None
    rak_id: str | None = None
    disease_id: str | None = None
    limit: int = Field(20, ge=1, le=100)
    cursor: str | None = None
