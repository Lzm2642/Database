from __future__ import annotations

from contextlib import contextmanager
from typing import Any, Iterator, Sequence

import pyodbc

from .config import Config

# A NO REVERT session must never be returned to a pool used for admin fixtures.
pyodbc.pooling = False


def connect() -> pyodbc.Connection:
    conn = pyodbc.connect(
        Config.connection_string(),
        autocommit=False,
        timeout=Config.DB_TIMEOUT,
    )
    try:
        if Config.DB_EXECUTION_USER:
            # NO REVERT must run as a top-level batch, not a prepared statement.
            # Fixed principal: deployment/request input never becomes SQL text.
            if Config.DB_EXECUTION_USER != 'app_user':
                raise pyodbc.OperationalError('08001', 'Unsupported application database identity')
            cursor = conn.cursor()
            try:
                cursor.execute("EXECUTE AS USER='app_user' WITH NO REVERT;")
                cursor.execute("""SELECT USER_NAME(), IS_MEMBER('role_app'), IS_MEMBER('db_owner'),
                    HAS_PERMS_BY_NAME('dbo.orders','OBJECT','DELETE'),
                    HAS_PERMS_BY_NAME('dbo.employee','OBJECT','UPDATE'),
                    HAS_PERMS_BY_NAME(DB_NAME(),'DATABASE','CREATE TABLE')""")
                principal, role, owner, delete_orders, update_staff, ddl = cursor.fetchone()
                if (principal != Config.DB_EXECUTION_USER or role != 1 or owner != 0
                        or any(value != 0 for value in (delete_orders, update_staff, ddl))):
                    raise pyodbc.OperationalError('08001', 'Application database identity is not restricted')
                conn.commit()
            finally:
                cursor.close()
        return conn
    except Exception:
        conn.close()
        raise


def _row_to_dict(cursor: pyodbc.Cursor, row: Sequence[Any]) -> dict[str, Any]:
    return {column[0]: value for column, value in zip(cursor.description, row)}


def query_all(sql: str, params: Sequence[Any] = ()) -> list[dict[str, Any]]:
    conn = connect()
    try:
        cursor = conn.cursor()
        cursor.execute(sql, tuple(params))
        rows = cursor.fetchall()
        result = [_row_to_dict(cursor, row) for row in rows]
        cursor.close()
        return result
    finally:
        conn.close()


def query_one(sql: str, params: Sequence[Any] = ()) -> dict[str, Any] | None:
    rows = query_all(sql, params)
    return rows[0] if rows else None


def execute(sql: str, params: Sequence[Any] = ()) -> int:
    conn = connect()
    try:
        cursor = conn.cursor()
        cursor.execute(sql, tuple(params))
        affected = cursor.rowcount
        cursor.close()
        conn.commit()
        return affected
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


@contextmanager
def transaction() -> Iterator[pyodbc.Cursor]:
    conn = connect()
    cursor = None
    try:
        cursor = conn.cursor()
        cursor.execute("SET XACT_ABORT ON; SET LOCK_TIMEOUT 10000;")
        yield cursor
        conn.commit()
    except Exception:
        try:
            conn.rollback()
        except pyodbc.Error:
            # A lost connection must not replace the original failure.
            pass
        raise
    finally:
        try:
            if cursor is not None:
                try:
                    cursor.close()
                except pyodbc.Error:
                    pass
        finally:
            try:
                conn.close()
            except pyodbc.Error:
                pass


def ping() -> bool:
    row = query_one("SELECT 1 AS ok")
    return bool(row and row["ok"] == 1)
