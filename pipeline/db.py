"""Conexão com o PostgreSQL e execução das pastas de SQL."""
import logging
import time
from pathlib import Path

import psycopg

from .config import SQL_DIR, Config, PipelineError

log = logging.getLogger(__name__)


def connect(cfg: Config, autocommit: bool = False) -> psycopg.Connection:
    try:
        return psycopg.connect(host=cfg.pg_host, port=cfg.pg_port, dbname=cfg.pg_db, user=cfg.pg_user,
                               password=cfg.pg_password, autocommit=autocommit, connect_timeout=10)
    except psycopg.OperationalError as e:
        raise PipelineError(
            f"Não conectou ao PostgreSQL em {cfg.pg_host}:{cfg.pg_port}/{cfg.pg_db}: {str(e).strip()}. "
            "Confira se o serviço está rodando, se o banco existe (createdb) e a senha no .env.") from e


def run_sql_folder(conn: psycopg.Connection, folder: str) -> None:
    for f in sorted((SQL_DIR / folder).glob("*.sql")):
        t0 = time.perf_counter()
        conn.execute(f.read_text(encoding="utf-8"))  # sem parâmetros: vários comandos por arquivo são aceitos
        log.info("SQL %s/%s em %.1fs", folder, f.name, time.perf_counter() - t0)


def set_params(conn: psycopg.Connection, load_id: str, load_complete: bool) -> None:
    """Valores lidos pelos SQLs com current_setting(); valem só dentro da transação."""
    conn.execute("SELECT set_config('pipeline.load_id', %s, true), set_config('pipeline.load_complete', %s, true)",
                 (load_id, "true" if load_complete else "false"))


def read_counts(conn: psycopg.Connection) -> dict:
    return {m: v for m, v in conn.execute("SELECT metric, value FROM _load_counts").fetchall()}


def ensure_control_tables(cfg: Config) -> None:
    with connect(cfg, autocommit=True) as conn:
        run_sql_folder(conn, "00_control")
        run_sql_folder(conn, "10_raw")
