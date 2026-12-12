"""Auth schemas — request / response models."""
from __future__ import annotations

from pydantic import BaseModel, Field


# ── Requests ────────────────────────────────────────────────────────────────


class LoginRequest(BaseModel):
    identifier: str = Field(..., description="Phone number or farmer_id")
    pin: str = Field(..., min_length=4, max_length=8)
    role: str | None = Field(None, description="Selected role: pengelola or petani")


class RegisterRequest(BaseModel):
    name: str = Field(..., min_length=2, max_length=120)
    phone: str = Field(..., min_length=8, max_length=24)
    pin: str = Field(..., min_length=4, max_length=8)
    role: str = Field("farmer", max_length=24)
    farmer_id: str | None = Field(None, max_length=40)
    kumbung_code: str = Field("A", max_length=24)
    kumbung_name: str | None = Field(None, max_length=120)
    manager_id: str | None = Field(None, max_length=64)
    kumbung_id: str | None = Field(None, max_length=64)


class GoogleLoginRequest(BaseModel):
    id_token: str


class RefreshRequest(BaseModel):
    refresh_token: str


class LogoutRequest(BaseModel):
    refresh_token: str


class ChangePinRequest(BaseModel):
    current_pin: str = Field(..., min_length=4, max_length=8)
    new_pin: str = Field(..., min_length=4, max_length=8)


# ── Responses ───────────────────────────────────────────────────────────────


class KumbungBrief(BaseModel):
    id: str
    code: str
    name: str
    manager_id: str | None = None
    is_primary: bool = False


class UserBrief(BaseModel):
    id: str
    name: str
    farmer_id: str | None = None
    role: str
    active_kumbung_id: str | None = None
    kumbungs: list[KumbungBrief] = []


class TokenResponse(BaseModel):
    access_token: str
    refresh_token: str
    expires_in: int
    user: UserBrief
