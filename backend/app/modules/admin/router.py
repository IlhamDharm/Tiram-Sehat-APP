"""Admin REST API router — Administrator auth and Pengelola account management."""
from __future__ import annotations

from fastapi import APIRouter, Depends, Query, Request, Response

from app.core.config import settings
from app.core.deps import require_admin
from app.core.exceptions import success_response
from app.modules.admin import service
from app.modules.admin.schemas import (
    AdminChangePasswordRequest,
    AdminLoginRequest,
    CreateFarmerRequest,
    CreateManagerRequest,
    ResetFarmerPinRequest,
    ResetManagerPinRequest,
    ToggleFarmerStatusRequest,
    ToggleManagerStatusRequest,
    UpdateFarmerRequest,
    UpdateManagerRequest,
)

router = APIRouter()


def _client_ip(request: Request) -> str | None:
    forwarded = request.headers.get("x-forwarded-for")
    if forwarded:
        return forwarded.split(",")[0].strip()
    return request.client.host if request.client else None


def _set_admin_cookie(response: Response, token: str) -> None:
    response.set_cookie(
        key=settings.ADMIN_COOKIE_NAME,
        value=token,
        max_age=settings.ADMIN_ACCESS_TTL_SECONDS,
        httponly=True,
        samesite="lax",
        secure=settings.is_admin_cookie_secure,
        path="/",
    )


def _clear_admin_cookie(response: Response) -> None:
    response.delete_cookie(
        key=settings.ADMIN_COOKIE_NAME,
        path="/",
        httponly=True,
        samesite="lax",
        secure=settings.is_admin_cookie_secure,
    )


@router.post("/auth/login")
async def admin_login(body: AdminLoginRequest, request: Request):
    """Authenticate an Administrator and issue an HttpOnly session cookie."""
    result = await service.admin_login(
        body.identifier,
        body.password,
        ip=_client_ip(request),
    )
    resp = success_response({
        "admin": result["admin"],
        "expires_in": result["expires_in"],
    })
    _set_admin_cookie(resp, result["access_token"])
    return resp


@router.post("/auth/logout")
async def admin_logout(_claims: dict[str, str] = Depends(require_admin)):
    """Clear Administrator session cookie."""
    resp = success_response({"message": "Logout berhasil"})
    _clear_admin_cookie(resp)
    return resp


@router.get("/auth/me")
async def admin_me(claims: dict[str, str] = Depends(require_admin)):
    """Return currently authenticated Administrator profile."""
    profile = await service.get_admin_profile(claims["user_id"])
    return success_response(profile)


@router.patch("/auth/password")
async def change_admin_password(
    body: AdminChangePasswordRequest,
    claims: dict[str, str] = Depends(require_admin),
):
    """Update Administrator password/PIN."""
    await service.change_admin_password(
        claims["user_id"],
        body.current_password,
        body.new_password,
    )
    return success_response({"message": "Sandi administrator berhasil diperbarui"})


@router.get("/stats")
async def get_admin_stats(_claims: dict[str, str] = Depends(require_admin)):
    """Return overview counters for Admin dashboard."""
    stats = await service.get_stats()
    return success_response(stats)


@router.get("/managers")
async def list_managers(
    q: str | None = Query(None, max_length=120),
    status: str = Query("all"),
    limit: int = Query(20, ge=1, le=100),
    offset: int = Query(0, ge=0),
    _claims: dict[str, str] = Depends(require_admin),
):
    """List Pengelola (`officer`) accounts with search, status filter, and pagination."""
    data = await service.list_managers(
        query=q,
        status=status,
        limit=limit,
        offset=offset,
    )
    return success_response(data)


@router.post("/managers", status_code=201)
async def create_manager(
    body: CreateManagerRequest,
    _claims: dict[str, str] = Depends(require_admin),
):
    """Create a new Pengelola (`officer`) account."""
    created = await service.create_manager(
        name=body.name,
        phone=body.phone,
        pin=body.pin,
        email=body.email,
        initial_kumbung=(
            body.initial_kumbung.model_dump() if body.initial_kumbung else None
        ),
    )
    return success_response(created, status_code=201)


@router.get("/managers/options")
async def list_manager_options(_claims: dict[str, str] = Depends(require_admin)):
    """Return compact list of Pengelola accounts for selector dropdowns."""
    items = await service.list_manager_options()
    return success_response(items)


@router.get("/managers/{manager_id}")
async def get_manager_detail(
    manager_id: str,
    _claims: dict[str, str] = Depends(require_admin),
):
    """Get Pengelola account detail including kumbungs and farmers."""
    detail = await service.get_manager_detail(manager_id)
    return success_response(detail)


@router.patch("/managers/{manager_id}")
async def update_manager(
    manager_id: str,
    body: UpdateManagerRequest,
    _claims: dict[str, str] = Depends(require_admin),
):
    """Update Pengelola profile information."""
    updated = await service.update_manager(
        manager_id=manager_id,
        name=body.name,
        phone=body.phone,
        email=body.email,
    )
    return success_response(updated)


@router.post("/managers/{manager_id}/reset-pin")
async def reset_manager_pin(
    manager_id: str,
    body: ResetManagerPinRequest,
    _claims: dict[str, str] = Depends(require_admin),
):
    """Reset Pengelola PIN and revoke active refresh tokens."""
    await service.reset_manager_pin(manager_id, body.new_pin)
    return success_response({"message": "PIN pengelola berhasil direset"})


@router.patch("/managers/{manager_id}/status")
async def toggle_manager_status(
    manager_id: str,
    body: ToggleManagerStatusRequest,
    _claims: dict[str, str] = Depends(require_admin),
):
    """Activate or deactivate a Pengelola account."""
    updated = await service.set_manager_status(manager_id, body.is_active)
    return success_response(updated)


@router.delete("/managers/{manager_id}")
async def delete_manager(
    manager_id: str,
    _claims: dict[str, str] = Depends(require_admin),
):
    """Delete a Pengelola account that has no operational records."""
    await service.delete_manager(manager_id)
    return success_response({"message": "Akun pengelola berhasil dihapus"})


# ── Petani (Farmer) Endpoints ───────────────────────────────────────────────


@router.get("/farmers")
async def list_farmers(
    q: str | None = Query(None, max_length=120),
    status: str = Query("all"),
    manager_id: str | None = Query(None),
    sort_by: str = Query("name"),
    sort_dir: str = Query("asc"),
    limit: int = Query(20, ge=1, le=100),
    offset: int = Query(0, ge=0),
    _claims: dict[str, str] = Depends(require_admin),
):
    """List Petani (`farmer`) accounts with search, filtering, sorting, and pagination."""
    data = await service.list_farmers(
        query=q,
        status=status,
        manager_id=manager_id,
        sort_by=sort_by,
        sort_dir=sort_dir,
        limit=limit,
        offset=offset,
    )
    return success_response(data)


@router.post("/farmers", status_code=201)
async def create_farmer(
    body: CreateFarmerRequest,
    _claims: dict[str, str] = Depends(require_admin),
):
    """Create a new Petani (`farmer`) account."""
    created = await service.create_farmer(
        name=body.name,
        phone=body.phone,
        pin=body.pin,
        manager_ids=body.manager_ids,
    )
    return success_response(created, status_code=201)


@router.get("/farmers/{farmer_uuid}")
async def get_farmer_detail(
    farmer_uuid: str,
    _claims: dict[str, str] = Depends(require_admin),
):
    """Get Petani account detail including linked Pengelola and assigned kumbungs."""
    detail = await service.get_farmer_detail(farmer_uuid)
    return success_response(detail)


@router.patch("/farmers/{farmer_uuid}")
async def update_farmer(
    farmer_uuid: str,
    body: UpdateFarmerRequest,
    _claims: dict[str, str] = Depends(require_admin),
):
    """Update Petani profile, optional PIN, and linked Pengelola."""
    updated = await service.update_farmer(
        farmer_uuid=farmer_uuid,
        name=body.name,
        phone=body.phone,
        pin=body.pin,
        manager_ids=body.manager_ids,
    )
    return success_response(updated)


@router.post("/farmers/{farmer_uuid}/reset-pin")
async def reset_farmer_pin(
    farmer_uuid: str,
    body: ResetFarmerPinRequest,
    _claims: dict[str, str] = Depends(require_admin),
):
    """Reset Petani PIN and revoke active refresh tokens."""
    await service.reset_farmer_pin(farmer_uuid, body.new_pin)
    return success_response({"message": "PIN petani berhasil direset"})


@router.patch("/farmers/{farmer_uuid}/status")
async def toggle_farmer_status(
    farmer_uuid: str,
    body: ToggleFarmerStatusRequest,
    _claims: dict[str, str] = Depends(require_admin),
):
    """Activate or deactivate a Petani account."""
    updated = await service.set_farmer_status(farmer_uuid, body.is_active)
    return success_response(updated)


@router.delete("/farmers/{farmer_uuid}")
async def delete_farmer(
    farmer_uuid: str,
    _claims: dict[str, str] = Depends(require_admin),
):
    """Delete a Petani account that has no operational records."""
    await service.delete_farmer(farmer_uuid)
    return success_response({"message": "Akun petani berhasil dihapus"})
