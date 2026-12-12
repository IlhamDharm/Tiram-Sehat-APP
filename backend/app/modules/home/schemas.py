"""Home summary schemas."""
from __future__ import annotations

from pydantic import BaseModel, Field


class RecentHarvestItem(BaseModel):
    id: str
    harvested_at: str
    weight_kg: float
    gross_income: int


class SelfCheckInfo(BaseModel):
    checked: int = 0
    target: int = 100


class KumbungIncomeItem(BaseModel):
    kumbung_id: str
    kumbung_code: str
    kumbung_name: str
    total_kg: float = 0.0
    total_income: int = 0
    today_income: int = 0


class HomeSummaryResponse(BaseModel):
    date: str
    today_kg: float = 0.0
    today_income: int = 0
    delta_pct: float = 0.0
    kumbung_id: str | None = None
    kumbung_name: str = "Kumbung..."
    batch_id: str | None = None
    batch_code: str | None = None
    total_kumbung_baglogs: int = 0
    active_baglogs: int = 0
    healthy_baglogs: int = 0
    contaminated_baglogs: int = 0
    baglog_breakdown: dict[str, int] = Field(default_factory=dict)
    self_check: SelfCheckInfo = Field(default_factory=SelfCheckInfo)
    recent_harvests: list[RecentHarvestItem] = Field(default_factory=list)
    all_kumbungs_total_income: int = 0
    all_kumbungs_total_kg: float = 0.0
    all_kumbungs_today_income: int = 0
    kumbung_incomes: list[KumbungIncomeItem] = Field(default_factory=list)


class UpdateBaglogTotalRequest(BaseModel):
    total_baglog: int = Field(..., ge=0, le=1_000_000)
    kumbung_id: str | None = None


class UpdateSelfCheckTargetRequest(BaseModel):
    target: int = Field(..., ge=1, le=100_000)
    kumbung_id: str | None = None
