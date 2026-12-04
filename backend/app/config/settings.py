import os
from pydantic_settings import BaseSettings, SettingsConfigDict

class Settings(BaseSettings):
    PROJECT_NAME: str = "GM Inventory Everywhere Sync API"
    ENVIRONMENT: str = "development"
    RESEND_API_KEY: str = ""
    EMAIL_FROM: str = "onboarding@resend.dev"
    PORT: int = 8000
    HOST: str = "0.0.0.0"
    
    # Database URL defaults to env or PostgreSQL
    DATABASE_URL: str = os.getenv(
        "DATABASE_URL",
        "sqlite:///./inventory_backend.db"
    )
    
    # Email deliverability + one-time-code delivery
    EMAIL_DNS_CHECK_ENABLED: bool = True
    EMAIL_DNS_TIMEOUT_SECONDS: float = 2.5
    SMTP_HOST: str = ""
    SMTP_PORT: int = 587
    SMTP_USER: str = ""
    SMTP_PASSWORD: str = ""
    SMTP_FROM: str = ""
    EMAIL_OTP_TTL_MINUTES: int = 10
    EMAIL_OTP_MAX_ATTEMPTS: int = 5
    EMAIL_OTP_RESEND_COOLDOWN_SECONDS: int = 60

    # Google OAuth client IDs accepted as ID-token audiences (comma separated)
    GOOGLE_CLIENT_IDS: str = ""
    GOOGLE_CLIENT_ID: str = ""

    # JWT / Auth
    JWT_SECRET: str = os.getenv("JWT_SECRET", "change-me-in-production")
    JWT_ALGORITHM: str = "HS256"
    JWT_ACCESS_EXPIRE_MINUTES: int = 30          # short-lived access token
    JWT_REFRESH_EXPIRE_DAYS: int = 30            # long-lived refresh token
    
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore"
    )

settings = Settings()
