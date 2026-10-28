from typing import List
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    PROJECT_NAME: str = "Smart Digital Closet"
    API_V1_STR: str = "/api/v1"
    ENVIRONMENT: str = "development"
    SECRET_KEY: str = "super_secret_development_key_please_change_in_production"
    ALGORITHM: str = "HS256"
    ACCESS_TOKEN_EXPIRE_MINUTES: int = 60 * 24  # 1 day

    # Database
    DATABASE_URL: str = "sqlite+aiosqlite:///./closet.db"

    # CORS
    BACKEND_CORS_ORIGINS: List[str] = ["*"]

    # External APIs
    OPENWEATHER_API_KEY: str = ""

    # Storage
    UPLOAD_DIR: str = "./uploads"
    BASE_URL: str = "http://localhost:8000"

    # AI & Vision
    REMBG_MODEL: str = "u2net"
    AI_MAX_FILE_SIZE: int = 15 * 1024 * 1024  # 15 MiB
    AI_MAX_REQUEST_SIZE: int = 16 * 1024 * 1024  # 16 MiB
    AI_MAX_PIXELS: int = 20_000_000
    AI_MAX_DIMENSION: int = 10_000
    AI_MIN_FOREGROUND_PIXELS: int = 32

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        case_sensitive=True,
        extra="allow"
    )


settings = Settings()
