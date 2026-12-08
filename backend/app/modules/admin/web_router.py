"""Admin web UI router — serves ultra-lightweight static dashboard at /admin."""
from __future__ import annotations

from pathlib import Path

from fastapi import APIRouter, HTTPException
from fastapi.responses import FileResponse, HTMLResponse

router = APIRouter()

_STATIC_DIR = Path(__file__).resolve().parent / "static"

_ALLOWED_ASSETS: dict[str, str] = {
    "admin.css": "text/css; charset=utf-8",
    "admin.js": "application/javascript; charset=utf-8",
    "logo.png": "image/png",
}

_SECURITY_HEADERS = {
    "X-Frame-Options": "DENY",
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "same-origin",
    "Content-Security-Policy": (
        "default-src 'self'; "
        "style-src 'self'; "
        "script-src 'self'; "
        "img-src 'self' data:; "
        "connect-src 'self'; "
        "frame-ancestors 'none'"
    ),
}


@router.get("/admin")
@router.get("/admin/")
async def admin_dashboard_page():
    """Serve the Administrator dashboard single-page HTML shell."""
    index_path = _STATIC_DIR / "index.html"
    if not index_path.is_file():
        raise HTTPException(status_code=404, detail="Dashboard page not found")

    html = index_path.read_text(encoding="utf-8")
    return HTMLResponse(
        content=html,
        headers={
            **_SECURITY_HEADERS,
            "Cache-Control": "no-store",
        },
    )


@router.get("/admin/assets/{asset_name}")
async def admin_dashboard_asset(asset_name: str):
    """Serve allowlisted CSS/JS static assets with cache headers."""
    media_type = _ALLOWED_ASSETS.get(asset_name)
    if not media_type:
        raise HTTPException(status_code=404, detail="Asset not found")

    asset_path = _STATIC_DIR / asset_name
    if not asset_path.is_file():
        raise HTTPException(status_code=404, detail="Asset not found")

    return FileResponse(
        path=asset_path,
        media_type=media_type,
        headers={
            "X-Content-Type-Options": "nosniff",
            "Cache-Control": "public, max-age=3600",
        },
    )
