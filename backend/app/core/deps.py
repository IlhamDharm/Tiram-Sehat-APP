"""Shared FastAPI dependencies for authentication and role guards."""
from __future__ import annotations

from fastapi import Header, Request

from app.core.config import settings
from app.core.exceptions import AppException
from app.core.security import decode_access_token

MANAGER_ROLES = {"officer", "admin", "pengelola"}
ADMIN_ROLES = {"admin"}
ADMIN_CSRF_HEADER = "x-admin-csrf"
_MUTATING_METHODS = {"POST", "PUT", "PATCH", "DELETE"}


def _decode_claims(authorization: str) -> dict[str, str]:
    token = authorization.removeprefix("Bearer ")
    try:
        payload = decode_access_token(token)
    except Exception as exc:  # jwt.ExpiredSignatureError / InvalidTokenError
        raise AppException(
            401, "UNAUTHENTICATED", "Token kedaluwarsa atau tidak valid"
        ) from exc

    user_id = payload.get("sub")
    if not user_id:
        raise AppException(
            401, "UNAUTHENTICATED", "Token tidak berisi identitas pengguna"
        )
    role = str(payload.get("role") or "farmer").lower()
    return {"user_id": str(user_id), "role": role}


def _decode_bearer(authorization: str) -> str:
    return _decode_claims(authorization)["user_id"]


async def get_current_user_id(
    authorization: str | None = Header(None),
) -> str:
    """Require a valid Bearer token and return the authenticated user id."""
    if not authorization or not authorization.startswith("Bearer "):
        raise AppException(
            401, "UNAUTHENTICATED", "Header Authorization tidak ditemukan"
        )
    return _decode_bearer(authorization)


async def get_current_user_claims(
    authorization: str | None = Header(None),
) -> dict[str, str]:
    """Require a valid Bearer token and return {'user_id', 'role'}."""
    if not authorization or not authorization.startswith("Bearer "):
        raise AppException(
            401, "UNAUTHENTICATED", "Header Authorization tidak ditemukan"
        )
    return _decode_claims(authorization)


async def require_manager(
    authorization: str | None = Header(None),
) -> dict[str, str]:
    """Require an authenticated Pengelola (officer/admin) account."""
    claims = await get_current_user_claims(authorization)
    if claims["role"] not in MANAGER_ROLES:
        raise AppException(
            403,
            "FORBIDDEN",
            "Fitur ini hanya dapat diakses oleh akun Pengelola.",
        )
    return claims


async def require_admin(
    request: Request,
    authorization: str | None = Header(None),
) -> dict[str, str]:
    """Require an authenticated Administrator (`admin`) via Bearer token or HttpOnly cookie."""
    if authorization:
        if not authorization.startswith("Bearer "):
            raise AppException(
                401, "UNAUTHENTICATED", "Format header Authorization tidak valid"
            )
        claims = _decode_claims(authorization)
    else:
        cookie_token = request.cookies.get(settings.ADMIN_COOKIE_NAME)
        if not cookie_token:
            raise AppException(
                401, "UNAUTHENTICATED", "Sesi administrator tidak ditemukan"
            )
        if request.method.upper() in _MUTATING_METHODS:
            if request.headers.get(ADMIN_CSRF_HEADER) != "1":
                raise AppException(
                    403,
                    "CSRF_FAILED",
                    "Permintaan tidak valid (header keamanan tidak ditemukan)",
                )
        claims = _decode_claims(f"Bearer {cookie_token}")

    if claims["role"] not in ADMIN_ROLES:
        raise AppException(
            403,
            "FORBIDDEN",
            "Fitur ini hanya dapat diakses oleh Administrator.",
        )
    return claims


async def get_optional_user_id(
    authorization: str | None = Header(None),
) -> str | None:
    """Allow anonymous access, but reject a malformed/expired token."""
    if not authorization:
        return None
    if not authorization.startswith("Bearer "):
        raise AppException(
            401, "UNAUTHENTICATED", "Format header Authorization tidak valid"
        )
    return _decode_bearer(authorization)


async def get_optional_user_claims(
    authorization: str | None = Header(None),
) -> dict[str, str] | None:
    """Optional Bearer claims for endpoints that support both public & scoped access."""
    if not authorization:
        return None
    if not authorization.startswith("Bearer "):
        raise AppException(
            401, "UNAUTHENTICATED", "Format header Authorization tidak valid"
        )
    return _decode_claims(authorization)
