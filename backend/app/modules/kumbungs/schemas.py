"""Kumbung schemas — request / response models."""
from __future__ import annotations

from pydantic import BaseModel, Field


class CreateKumbungRequest(BaseModel):
    name: str = Field(..., min_length=2, max_length=120)
    code: str = Field(..., min_length=1, max_length=24)
    address: str | None = Field(None, max_length=255)


class UpdateKumbungRequest(BaseModel):
    name: str = Field(..., min_length=2, max_length=120)
    code: str = Field(..., min_length=1, max_length=24)
    address: str | None = Field(None, max_length=255)


class SwitchKumbungRequest(BaseModel):
    kumbung_id: str = Field(..., min_length=1)


class ManagerBrief(BaseModel):
    id: str
    name: str
    phone: str | None = None
    kumbung_count: int = 0


class KumbungOut(BaseModel):
    id: str
    code: str
    name: str
    address: str | None = None
    manager_id: str | None = None
    is_active: bool = True
    is_primary: bool = False


class ManageFarmerRequest(BaseModel):
    name: str = Field(..., min_length=2, max_length=120)
    phone: str = Field(..., min_length=8, max_length=24)
    pin: str = Field("123456", min_length=4, max_length=8)
    farmer_id: str | None = Field(None, max_length=40)
    kumbung_id: str | None = Field(None, max_length=64)
    kumbung_ids: list[str] = Field(default_factory=list)
    notes: str | None = Field(None, max_length=255)


class UpdateFarmerRequest(BaseModel):
    name: str = Field(..., min_length=2, max_length=120)
    phone: str = Field(..., min_length=8, max_length=24)
    pin: str | None = Field(None, min_length=4, max_length=8)
    farmer_id: str | None = Field(None, max_length=40)
    kumbung_ids: list[str] | None = None
    notes: str | None = Field(None, max_length=255)


class ToggleFarmerStatusRequest(BaseModel):
    is_active: bool
