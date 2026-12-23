from __future__ import annotations

import os
from pathlib import Path

try:
    from dotenv import load_dotenv
except ImportError:
    load_dotenv = None

BASE_DIR = Path(__file__).resolve().parent.parent

if load_dotenv is not None:
    load_dotenv(BASE_DIR / ".env")


class Config:
    SECRET_KEY = os.getenv("FLASK_SECRET_KEY", "dev-only-change-me")
    HOST = os.getenv("FLASK_HOST", "127.0.0.1")
    PORT = int(os.getenv("FLASK_PORT", "5000"))
    DEBUG = os.getenv("FLASK_DEBUG", "1") == "1"

    DB_DRIVER = os.getenv("DB_DRIVER", "ODBC Driver 18 for SQL Server")
    DB_SERVER = os.getenv("DB_SERVER", r".\SQLEXPRESS")
    DB_NAME = os.getenv("DB_NAME", "HeyTeaStoreDB")
    DB_TRUSTED_CONNECTION = os.getenv("DB_TRUSTED_CONNECTION", "yes")
    DB_ENCRYPT = os.getenv("DB_ENCRYPT", "yes")
    DB_TRUST_SERVER_CERTIFICATE = os.getenv("DB_TRUST_SERVER_CERTIFICATE", "yes")
    DB_TIMEOUT = int(os.getenv("DB_TIMEOUT", "5"))
    # Every application connection is restricted before any business SQL runs.
    # Empty is reserved for administrative fixture/migration tools.
    DB_EXECUTION_USER = os.getenv("DB_EXECUTION_USER", "app_user")

    LOG_FILE = os.getenv("LOG_FILE", str(BASE_DIR / "logs" / "app.log"))

    @classmethod
    def connection_string(cls) -> str:
        override = os.getenv("DB_CONNECTION_STRING")
        if override:
            return override
        parts = [
            f"DRIVER={{{cls.DB_DRIVER}}}",
            f"SERVER={cls.DB_SERVER}",
            f"DATABASE={cls.DB_NAME}",
            f"Trusted_Connection={cls.DB_TRUSTED_CONNECTION}",
            f"Encrypt={cls.DB_ENCRYPT}",
            f"TrustServerCertificate={cls.DB_TRUST_SERVER_CERTIFICATE}",
        ]
        return ";".join(parts) + ";"
