"""Home service — business logic for dashboard summary."""
from __future__ import annotations

from datetime import datetime, timedelta, timezone

from app.modules.home import repository
from app.modules.home.schemas import (
    HomeSummaryResponse,
    KumbungIncomeItem,
    RecentHarvestItem,
    SelfCheckInfo,
    UpdateBaglogTotalRequest,
    UpdateSelfCheckTargetRequest,
)

_WIB_TZ = timezone(timedelta(hours=7))


def _today_wib_str() -> str:
    """Return today's YYYY-MM-DD date string in Asia/Jakarta (UTC+7)."""
    return datetime.now(_WIB_TZ).date().isoformat()


def compute_baglog_cycle(
    *,
    total_kumbung_baglogs: int,
    treatable_count: int,
    discarded_count: int,
) -> dict[str, object]:
    """Compute baglog cycle counts from manual kumbung total and dynamic scan history.

    - total_kumbung_baglogs: Manual total stock for the active kumbung/batch.
    - bisa_diobati: Scans still waiting/in treatment (`treatable`).
    - dibuang / afkir: Scans flagged must_discard or already discarded.
    - healthy_baglogs: Remaining healthy productive baglogs (>= 0).
    - active_baglogs: Follows healthy productive baglogs as requested.
    """
    total_kumbung = max(0, int(total_kumbung_baglogs))
    treatable = max(0, int(treatable_count))
    discarded = max(0, int(discarded_count))
    healthy = max(0, total_kumbung - treatable - discarded)

    return {
        "total_kumbung_baglogs": total_kumbung,
        "active_baglogs": healthy,
        "healthy_baglogs": healthy,
        "contaminated_baglogs": treatable + discarded,
        "baglog_breakdown": {
            "sehat": healthy,
            "bisa_diobati": treatable,
            "dibuang": discarded,
        },
    }


async def get_summary(
    target_date: str | None = None,
    kumbung_id: str | None = None,
    user_id: str | None = None,
    role: str | None = None,
) -> HomeSummaryResponse:
    """Compile and return dashboard summary for the given date and kumbung."""
    if not target_date:
        target_date = _today_wib_str()

    row = await repository.get_home_summary_data(
        date_str=target_date,
        kumbung_id=kumbung_id,
        user_id=user_id,
    )

    if not row:
        cycle = compute_baglog_cycle(
            total_kumbung_baglogs=0,
            treatable_count=0,
            discarded_count=0,
        )
        return HomeSummaryResponse(
            date=target_date,
            today_kg=0.0,
            today_income=0,
            delta_pct=0.0,
            total_kumbung_baglogs=int(cycle["total_kumbung_baglogs"]),  # type: ignore[arg-type]
            active_baglogs=int(cycle["active_baglogs"]),  # type: ignore[arg-type]
            healthy_baglogs=int(cycle["healthy_baglogs"]),  # type: ignore[arg-type]
            contaminated_baglogs=int(cycle["contaminated_baglogs"]),  # type: ignore[arg-type]
            baglog_breakdown=cycle["baglog_breakdown"],  # type: ignore[arg-type]
            self_check=SelfCheckInfo(checked=0, target=100),
            recent_harvests=[],
        )

    cycle = compute_baglog_cycle(
        total_kumbung_baglogs=int(row.get("total_kumbung_baglogs", 0) or 0),
        treatable_count=int(row.get("treatable_count", 0) or 0),
        discarded_count=int(row.get("discarded_count", 0) or 0),
    )

    sc_data = row.get("self_check") or {}
    self_check = SelfCheckInfo(
        checked=int(sc_data.get("checked", 0)),
        target=int(sc_data.get("target", 100)),
    )

    raw_harvests = row.get("recent_harvests") or []
    recent_harvests: list[RecentHarvestItem] = []
    if isinstance(raw_harvests, list):
        for h in raw_harvests:
            if isinstance(h, dict) and "id" in h:
                recent_harvests.append(
                    RecentHarvestItem(
                        id=str(h["id"]),
                        harvested_at=str(h.get("harvested_at", "")),
                        weight_kg=float(h.get("weight_kg", 0.0)),
                        gross_income=int(h.get("gross_income", 0)),
                    )
                )

    kumbung_incomes: list[KumbungIncomeItem] = []
    all_total_income = 0
    all_total_kg = 0.0
    all_today_income = 0
    if user_id and (role or "").lower() in ("officer", "admin", "pengelola"):
        raw_incomes = await repository.get_manager_kumbungs_income_summary(
            manager_id=user_id,
            date_str=target_date,
        )
        for item in raw_incomes:
            inc = KumbungIncomeItem(
                kumbung_id=str(item["kumbung_id"]),
                kumbung_code=str(item["kumbung_code"]),
                kumbung_name=str(item["kumbung_name"]),
                total_kg=float(item.get("total_kg", 0.0) or 0.0),
                total_income=int(item.get("total_income", 0) or 0),
                today_income=int(item.get("today_income", 0) or 0),
            )
            kumbung_incomes.append(inc)
            all_total_income += inc.total_income
            all_total_kg += inc.total_kg
            all_today_income += inc.today_income

    return HomeSummaryResponse(
        date=target_date,
        today_kg=float(row.get("today_kg", 0.0) or 0.0),
        today_income=int(row.get("today_income", 0) or 0),
        delta_pct=float(row.get("delta_pct", 0.0) or 0.0),
        kumbung_id=str(row["kumbung_id"]) if row.get("kumbung_id") else None,
        kumbung_name=str(row.get("kumbung_name") or "Kumbung..."),
        batch_id=str(row["batch_id"]) if row.get("batch_id") else None,
        batch_code=str(row["batch_code"]) if row.get("batch_code") else None,
        total_kumbung_baglogs=int(cycle["total_kumbung_baglogs"]),  # type: ignore[arg-type]
        active_baglogs=int(cycle["active_baglogs"]),  # type: ignore[arg-type]
        healthy_baglogs=int(cycle["healthy_baglogs"]),  # type: ignore[arg-type]
        contaminated_baglogs=int(cycle["contaminated_baglogs"]),  # type: ignore[arg-type]
        baglog_breakdown=cycle["baglog_breakdown"],  # type: ignore[arg-type]
        self_check=self_check,
        recent_harvests=recent_harvests,
        all_kumbungs_total_income=all_total_income,
        all_kumbungs_total_kg=all_total_kg,
        all_kumbungs_today_income=all_today_income,
        kumbung_incomes=kumbung_incomes,
    )


async def update_baglog_total(
    payload: UpdateBaglogTotalRequest,
    user_id: str | None = None,
) -> HomeSummaryResponse:
    """Persist manual kumbung baglog total and return updated dashboard summary."""
    await repository.upsert_kumbung_total_baglogs(
        total_baglog=payload.total_baglog,
        kumbung_id=payload.kumbung_id,
        user_id=user_id,
    )
    return await get_summary(
        kumbung_id=payload.kumbung_id,
        user_id=user_id,
    )


async def update_self_check_target(
    payload: UpdateSelfCheckTargetRequest,
    user_id: str | None = None,
    target_date: str | None = None,
) -> HomeSummaryResponse:
    """Persist daily self-check baglog target and return updated dashboard summary."""
    date_str = target_date or _today_wib_str()
    await repository.upsert_daily_check_target(
        target=payload.target,
        date_str=date_str,
        kumbung_id=payload.kumbung_id,
        user_id=user_id,
    )
    return await get_summary(
        target_date=date_str,
        kumbung_id=payload.kumbung_id,
        user_id=user_id,
    )
