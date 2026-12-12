"""Home router — dashboard summary endpoints."""
from __future__ import annotations

from typing import Optional

from fastapi import APIRouter, Depends, Query

from app.core.deps import get_current_user_id, get_optional_user_claims
from app.core.exceptions import success_response
from app.modules.home import service
from app.modules.home.schemas import (
    UpdateBaglogTotalRequest,
    UpdateSelfCheckTargetRequest,
)

router = APIRouter()


@router.get("/summary")
async def get_home_summary(
    date: Optional[str] = Query(None, description="Date in YYYY-MM-DD format"),
    kumbung_id: Optional[str] = Query(None, description="Optional filter by kumbung UUID"),
    claims: Optional[dict[str, str]] = Depends(get_optional_user_claims),
):
    """Get aggregated home/beranda dashboard data."""
    summary = await service.get_summary(
        target_date=date,
        kumbung_id=kumbung_id,
        user_id=claims["user_id"] if claims else None,
        role=claims["role"] if claims else None,
    )
    return success_response(summary.model_dump())


@router.patch("/baglog-total")
async def update_baglog_total(
    payload: UpdateBaglogTotalRequest,
    user_id: str = Depends(get_current_user_id),
):
    """Set or update the manual total baglog stock for the user's active kumbung."""
    summary = await service.update_baglog_total(payload, user_id=user_id)
    return success_response(summary.model_dump())


@router.patch("/self-check-target")
async def update_self_check_target(
    payload: UpdateSelfCheckTargetRequest,
    user_id: str = Depends(get_current_user_id),
):
    """Set or update the daily self-check baglog target for the active kumbung."""
    summary = await service.update_self_check_target(payload, user_id=user_id)
    return success_response(summary.model_dump())
