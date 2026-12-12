"""Admin schemas — request / response models for Administrator dashboard."""
from __future__ import annotations

from datetime import datetime
from pydantic import BaseModel, Field


# ── Requests ────────────────────────────────────────────────────────────────


class AdminLoginRequest(BaseModel):
    identifier: str = Field(..., min_length=3, max_length=120)
    password: str = Field(..., min_length=4, max_length=72)


class AdminChangePasswordRequest(BaseModel):
    current_password: str = Field(..., min_length=4, max_length=72)
    new_password: str = Field(..., min_length=6, max_length=72)


class InitialKumbungInput(BaseModel):
    code: str = Field(..., min_length=1, max_length=24)
    name: str = Field(..., min_length=2, max_length=120)
    address: str | None = Field(None, max_length=255)


class CreateManagerRequest(BaseModel):
    name: str = Field(..., min_length=2, max_length=120)
    phone: str = Field(..., min_length=8, max_length=24)
    pin: str = Field(..., min_length=4, max_length=8)
    email: str | None = Field(None, max_length=160)
    initial_kumbung: InitialKumbungInput | None = None


class UpdateManagerRequest(BaseModel):
    name: str = Field(..., min_length=2, max_length=120)
    phone: str = Field(..., min_length=8, max_length=24)
    email: str | None = Field(None, max_length=160)


class ResetManagerPinRequest(BaseModel):
    new_pin: str = Field(..., min_length=4, max_length=8)


class ToggleManagerStatusRequest(BaseModel):
    is_active: bool


class CreateFarmerRequest(BaseModel):
    name: str = Field(..., min_length=2, max_length=120)
    phone: str = Field(..., min_length=8, max_length=24)
    pin: str = Field(..., min_length=4, max_length=8)
    manager_ids: list[str] = Field(..., min_length=1)


class UpdateFarmerRequest(BaseModel):
    name: str = Field(..., min_length=2, max_length=120)
    phone: str = Field(..., min_length=8, max_length=24)
    pin: str | None = Field(None, min_length=4, max_length=8)
    manager_ids: list[str] | None = None


class ResetFarmerPinRequest(BaseModel):
    new_pin: str = Field(..., min_length=4, max_length=8)


class ToggleFarmerStatusRequest(BaseModel):
    is_active: bool


# ── Responses ───────────────────────────────────────────────────────────────


class AdminProfileOut(BaseModel):
    id: str
    name: str
    phone: str | None = None
    email: str | None = None
    role: str
    is_active: bool = True


class AdminStatsOut(BaseModel):
    managers_total: int = 0
    managers_active: int = 0
    managers_inactive: int = 0
    kumbungs_active: int = 0
    farmers_total: int = 0
    farmers_active: int = 0


class ManagerListItemOut(BaseModel):
    id: str
    name: str
    phone: str | None = None
    email: str | None = None
    is_active: bool = True
    kumbung_count: int = 0
    farmer_count: int = 0
    created_at: datetime | None = None
    updated_at: datetime | None = None


class ManagerKumbungBrief(BaseModel):
    id: str
    code: str
    name: str
    address: str | None = None
    is_active: bool = True


class ManagerFarmerBrief(BaseModel):
    id: str
    name: str
    phone: str | None = None
    farmer_id: str | None = None
    status: str = "active"
    is_active: bool = True


class ManagerDetailOut(ManagerListItemOut):
    kumbungs: list[ManagerKumbungBrief] = []
    farmers: list[ManagerFarmerBrief] = []


class FarmerManagerBrief(BaseModel):
    id: str
    name: str
    phone: str | None = None
    status: str = "active"


class FarmerListItemOut(BaseModel):
    id: str
    name: str
    phone: str | None = None
    is_active: bool = True
    manager_names: list[str] = []
    managers: list[FarmerManagerBrief] = []
    kumbung_count: int = 0
    created_at: datetime | None = None
    updated_at: datetime | None = None


class FarmerDetailOut(FarmerListItemOut):
    kumbungs: list[ManagerKumbungBrief] = []
