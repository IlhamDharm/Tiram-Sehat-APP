from __future__ import annotations

from pathlib import Path
from pydantic_settings import BaseSettings

_BACKEND_DIR = Path(__file__).resolve().parent.parent.parent
_BACKEND_ENV_FILE = _BACKEND_DIR / ".env"


class Settings(BaseSettings):
    """Application-wide configuration loaded from environment / .env file."""

    APP_ENV: str = "development"
    PORT: int = 8000

    # ── Database (Neon PostgreSQL) ───────────────────
    DATABASE_URL: str = ""
    DATABASE_URL_POOLED: str = ""
    NEON_DATABASE_URL: str = ""
    DB_POOL_MAX_SIZE: int = 5

    # ── Auth ─────────────────────────────────────────
    JWT_SECRET: str = "change-me"
    JWT_ACCESS_TTL_SECONDS: int = 900        # 15 minutes
    REFRESH_TTL_SECONDS: int = 2_592_000     # 30 days
    PIN_HASH_ROUNDS: int = 12

    # ── Admin Web Dashboard ──────────────────────────
    ADMIN_ACCESS_TTL_SECONDS: int = 3600     # 60 minutes
    ADMIN_COOKIE_NAME: str = "ts_admin_token"
    ADMIN_COOKIE_SECURE: bool | None = None

    # ── Cloudinary ───────────────────────────────────
    CLOUDINARY_CLOUD_NAME: str = ""
    CLOUDINARY_API_KEY: str = ""
    CLOUDINARY_API_SECRET: str = ""
    CLOUDINARY_UPLOAD_PRESET: str = "tiramsehat_uploads"
    CLOUDINARY_FOLDER: str = "tiramsehat"

    # ── Hugging Face Space (ML Inference) ────────────
    HF_SPACE_URL: str = ""
    HF_INTERNAL_SECRET: str = ""
    HF_TIMEOUT_SECONDS: int = 60
    HF_MAX_RETRIES: int = 3

    # ── Local TFLite Model ───────────────────────────
    PRELOAD_ML_MODEL: bool = True
    ML_MODEL_PATH: str = ""
    ML_MODEL_VERSION: str = "unified-yolo-mobilenetv2-v8.8.1"

    # ── CORS ─────────────────────────────────────────
    CORS_ORIGINS: str = "*"

    @property
    def is_admin_cookie_secure(self) -> bool:
        if self.ADMIN_COOKIE_SECURE is not None:
            return self.ADMIN_COOKIE_SECURE
        return self.APP_ENV.strip().lower() == "production"

    class Config:
        env_file = (".env", str(_BACKEND_ENV_FILE))
        extra = "ignore"


settings = Settings()
