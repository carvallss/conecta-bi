"""Registro das cargas (load.log) e das páginas (load.page).

Usa uma conexão em autocommit, separada da transação do load: o registro
sobrevive mesmo se o load falhar e for desfeito.
"""
import subprocess
from datetime import datetime, timezone

from psycopg import sql

from .config import ROOT


def new_load_id() -> str:
    return datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S")


def code_version() -> str:
    try:
        out = subprocess.run(["git", "rev-parse", "--short", "HEAD"], cwd=ROOT, capture_output=True, text=True, timeout=5)
        return out.stdout.strip() or "unknown"
    except (OSError, subprocess.SubprocessError):
        return "unknown"


def _upsert(conn, table: str, keys: dict, fields: dict) -> None:
    cols = {**keys, **fields}
    q = sql.SQL("INSERT INTO {t} ({c}) VALUES ({v}) ON CONFLICT ({k}) DO ").format(
        t=sql.Identifier("load", table),
        c=sql.SQL(", ").join(map(sql.Identifier, cols)),
        v=sql.SQL(", ").join(sql.Placeholder() * len(cols)),
        k=sql.SQL(", ").join(map(sql.Identifier, keys)),
    )
    if fields:
        q += sql.SQL("UPDATE SET {}").format(sql.SQL(", ").join(
            sql.SQL("{0} = EXCLUDED.{0}").format(sql.Identifier(c)) for c in fields))
    else:
        q += sql.SQL("NOTHING")
    conn.execute(q, list(cols.values()))


def start(conn, load_id: str, source: str, **fields) -> None:
    _upsert(conn, "log", {"load_id": load_id, "source": source},
            {"status": "running", "started_at": datetime.now(timezone.utc), "finished_at": None,
             "code_version": code_version(), "last_error": None, **fields})


def update(conn, load_id: str, source: str, **fields) -> None:
    _upsert(conn, "log", {"load_id": load_id, "source": source}, fields)


def finish(conn, load_id: str, source: str, status: str, **fields) -> None:
    _upsert(conn, "log", {"load_id": load_id, "source": source},
            {"status": status, "finished_at": datetime.now(timezone.utc), **fields})


def page(conn, load_id: str, page_no: int, **fields) -> None:
    _upsert(conn, "page", {"load_id": load_id, "page": page_no},
            {"fetched_at": datetime.now(timezone.utc), **fields})
