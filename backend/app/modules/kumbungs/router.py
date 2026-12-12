"""Kumbungs router — endpoints for managers, kumbung listing, creation & switching."""
from __future__ import annotations

from fastapi import APIRouter, Depends

from app.core.deps import get_current_user_claims, require_manager
from app.core.exceptions import success_response
from app.modules.kumbungs import service
from app.modules.kumbungs.schemas import (
    CreateKumbungRequest,
    ManageFarmerRequest,
    SwitchKumbungRequest,
    ToggleFarmerStatusRequest,
    UpdateFarmerRequest,
    UpdateKumbungRequest,
)

router = APIRouter()


@router.get("/managers")
async def list_managers():
    """Public endpoint for Register dropdown: list active Pengelola accounts."""
    items = await service.list_managers()
    return success_response(items)


@router.get("/by-manager/{manager_id}")
async def list_by_manager(manager_id: str):
    """Public endpoint for Register dropdown: list kumbungs owned by a Pengelola."""
    items = await service.list_kumbungs_by_manager(manager_id)
    return success_response(items)


@router.get("/mine")
async def list_my_kumbungs(
    claims: dict[str, str] = Depends(get_current_user_claims),
):
    """Return kumbungs accessible by the logged-in Pengelola or Petani."""
    items = await service.list_mine(claims["user_id"], claims["role"])
    return success_response(items)


@router.post("", status_code=201)
async def create_kumbung(
    payload: CreateKumbungRequest,
    claims: dict[str, str] = Depends(require_manager),
):
    """Create a new kumbung owned by the authenticated Pengelola."""
    created = await service.create_kumbung(
        manager_id=claims["user_id"],
        code=payload.code,
        name=payload.name,
        address=payload.address,
    )
    return success_response(created, status_code=201)


@router.patch("/{kumbung_id}")
async def update_kumbung(
    kumbung_id: str,
    payload: UpdateKumbungRequest,
    claims: dict[str, str] = Depends(require_manager),
):
    """Update kumbung name/code/address owned by the authenticated Pengelola."""
    updated = await service.update_kumbung(
        manager_id=claims["user_id"],
        kumbung_id=kumbung_id,
        code=payload.code,
        name=payload.name,
        address=payload.address,
    )
    return success_response(updated)


@router.delete("/{kumbung_id}")
async def delete_kumbung(
    kumbung_id: str,
    claims: dict[str, str] = Depends(require_manager),
):
    """Delete a kumbung owned by the authenticated Pengelola."""
    await service.delete_kumbung(
        manager_id=claims["user_id"],
        kumbung_id=kumbung_id,
    )
    return success_response({"message": "Kumbung berhasil dihapus"})


@router.post("/switch")
async def switch_kumbung(
    payload: SwitchKumbungRequest,
    claims: dict[str, str] = Depends(get_current_user_claims),
):
    """Switch active kumbung (validated within the user's Pengelola)."""
    active = await service.switch_kumbung(
        user_id=claims["user_id"],
        role=claims["role"],
        kumbung_id=payload.kumbung_id,
    )
    return success_response(active)


@router.get("/farmers")
async def list_my_farmers(
    claims: dict[str, str] = Depends(require_manager),
):
    """List farmers managed by the authenticated Pengelola."""
    items = await service.list_farmers_for_manager(claims["user_id"])
    return success_response(items)


@router.post("/farmers", status_code=201)
async def add_my_farmer(
    payload: ManageFarmerRequest,
    claims: dict[str, str] = Depends(require_manager),
):
    """Create or link a farmer account under the authenticated Pengelola."""
    farmer = await service.add_farmer_for_manager(
        manager_id=claims["user_id"],
        name=payload.name,
        phone=payload.phone,
        pin=payload.pin,
        farmer_id=payload.farmer_id,
        kumbung_id=payload.kumbung_id,
        kumbung_ids=payload.kumbung_ids,
        notes=payload.notes,
    )
    return success_response(farmer, status_code=201)


@router.patch("/farmers/{farmer_uuid}")
async def update_my_farmer(
    farmer_uuid: str,
    payload: UpdateFarmerRequest,
    claims: dict[str, str] = Depends(require_manager),
):
    """Update a managed farmer's details, optional PIN/password, and kumbung assignments."""
    updated = await service.update_farmer_for_manager(
        manager_id=claims["user_id"],
        farmer_uuid=farmer_uuid,
        name=payload.name,
        phone=payload.phone,
        pin=payload.pin,
        farmer_id=payload.farmer_id,
        kumbung_ids=payload.kumbung_ids,
        notes=payload.notes,
    )
    return success_response(updated)


@router.patch("/farmers/{farmer_uuid}/status")
async def toggle_my_farmer_status(
    farmer_uuid: str,
    payload: ToggleFarmerStatusRequest,
    claims: dict[str, str] = Depends(require_manager),
):
    """Activate or deactivate a farmer under the authenticated Pengelola."""
    await service.set_farmer_status_for_manager(
        manager_id=claims["user_id"],
        farmer_uuid=farmer_uuid,
        is_active=payload.is_active,
    )
    return success_response({
        "id": farmer_uuid,
        "is_active": payload.is_active,
        "status": "active" if payload.is_active else "inactive",
    })


@router.delete("/farmers/{farmer_uuid}")
async def remove_my_farmer(
    farmer_uuid: str,
    claims: dict[str, str] = Depends(require_manager),
):
    """Deactivate a farmer's relationship under the authenticated Pengelola."""
    await service.remove_farmer_for_manager(
        manager_id=claims["user_id"],
        farmer_uuid=farmer_uuid,
    )
    return success_response({"message": "Akun petani dinonaktifkan dari pengelola"})
