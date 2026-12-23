from __future__ import annotations

import hashlib
import hmac
import secrets

DEMO_PASSWORD = "Demo@123"
_ITERATIONS = 240_000


def hash_password(
    password: str,
    *,
    salt: str | None = None,
    iterations: int = _ITERATIONS,
) -> str:
    salt = salt or secrets.token_hex(16)
    digest = hashlib.pbkdf2_hmac(
        "sha256",
        password.encode("utf-8"),
        bytes.fromhex(salt),
        iterations,
    )
    return f"pbkdf2_sha256${iterations}${salt}${digest.hex()}"


def verify_password(password: str, stored: str) -> bool:
    try:
        algorithm, iterations_text, salt, expected = stored.split("$", 3)
        if algorithm != "pbkdf2_sha256":
            return False
        digest = hashlib.pbkdf2_hmac(
            "sha256",
            password.encode("utf-8"),
            bytes.fromhex(salt),
            int(iterations_text),
        )
        return hmac.compare_digest(digest.hex(), expected)
    except (TypeError, ValueError):
        return False


_PASSWORD_HASH = hash_password(DEMO_PASSWORD)

ACCOUNTS: dict[str, dict[str, str]] = {
    "E001": {
        "username": "E001",
        "kind": "employee",
        "employee_code": "E001",
        "display_name": "陈店长",
        "password_hash": _PASSWORD_HASH,
    },
    "E002": {
        "username": "E002",
        "kind": "employee",
        "employee_code": "E002",
        "display_name": "林店员",
        "password_hash": _PASSWORD_HASH,
    },
    "E003": {
        "username": "E003",
        "kind": "employee",
        "employee_code": "E003",
        "display_name": "周库管",
        "password_hash": _PASSWORD_HASH,
    },
    "E005": {
        "username": "E005",
        "kind": "employee",
        "employee_code": "E005",
        "display_name": "郑库管",
        "password_hash": _PASSWORD_HASH,
    },
    "13800000001": {
        "username": "13800000001",
        "kind": "member",
        "phone": "13800000001",
        "display_name": "张三",
        "password_hash": _PASSWORD_HASH,
    },
}


def get_account(username: str | None) -> dict[str, str] | None:
    if not username:
        return None
    key = username.strip()
    return ACCOUNTS.get(key) or ACCOUNTS.get(key.upper())
