"""Carga dos arquivos raw no PostgreSQL e execução dos SQLs da stage e do DW, numa única transação."""
import gzip
import json
import logging
import re
import unicodedata
from decimal import Decimal
from pathlib import Path

from psycopg import sql

from . import load_log
from .config import RAW_DIR, Config, PipelineError
from .db import connect, ensure_control_tables, read_counts, run_sql_folder, set_params
from .extract_ug import FILE_STEM, read_ug

log = logging.getLogger(__name__)
SOURCE = "stage"
COUNT_COLUMNS = {"inserted", "updated", "unchanged", "rejected", "sentinel_dates", "hist_new",
                 "ug_lidas", "ug_unicas", "ug_versoes_antigas", "ug_duplicadas"}


def column_name(name: str) -> str:
    s = unicodedata.normalize("NFKD", str(name)).encode("ascii", "ignore").decode()
    return re.sub(r"\W+", "_", s).strip("_").lower() or "coluna"


def latest_load_dir(raw_dir: Path) -> Path:
    dirs = sorted(d for d in raw_dir.glob("*") if d.is_dir() and any(d.glob("page_*.json.gz")))
    if not dirs:
        raise PipelineError(f"Nenhuma carga extraída em {raw_dir}. Rode `python -m pipeline extract` antes.")
    return dirs[-1]


def _read_page(f: Path) -> dict:
    return json.loads(gzip.decompress(f.read_bytes()), parse_float=Decimal)


def _copy_contratos(conn, load_id: str, pages: list[Path]) -> int:
    rows = 0
    with conn.cursor().copy("COPY raw.contratos (load_id, page, id, payload) FROM STDIN") as cp:
        for f in pages:
            page_no = int(f.name[5:10])
            for rec in _read_page(f)["data"]:
                # Decimal vira texto (sem perder casas); \u0000 é proibido em jsonb
                payload = json.dumps(rec, default=str, ensure_ascii=False).replace("\\u0000", "")
                cp.write_row((load_id, page_no, rec["id"], payload))
                rows += 1
    return rows


def _copy_ug(conn, load_id: str, path: Path) -> None:
    df = read_ug(path)
    cols, seen = [], set()
    for c in df.columns:
        name = column_name(c)
        while name in seen or name in ("linha", "load_id"):
            name += "_"
        seen.add(name)
        cols.append(name)
    conn.execute("DROP TABLE IF EXISTS raw.unidades_gestoras")
    conn.execute(sql.SQL("CREATE TABLE raw.unidades_gestoras (linha int, load_id text, {})").format(
        sql.SQL(", ").join(sql.SQL("{} text").format(sql.Identifier(c)) for c in cols)))
    copy_sql = sql.SQL("COPY raw.unidades_gestoras (linha, load_id, {}) FROM STDIN").format(
        sql.SQL(", ").join(map(sql.Identifier, cols)))
    with conn.cursor().copy(copy_sql) as cp:
        for i, row in enumerate(df.itertuples(index=False), start=1):
            cp.write_row((i, load_id, *row))
    log.info("raw.unidades_gestoras: %s linhas, colunas %s", len(df), cols)


def load(cfg: Config, load_id: str | None = None, snapshot_dir: str | None = None, raw_dir: Path = RAW_DIR) -> str:
    if snapshot_dir:
        src = Path(snapshot_dir)
    elif load_id:
        src = raw_dir / load_id
    else:
        src = latest_load_dir(raw_dir)
    load_id = src.name
    pages = sorted(src.glob("page_*.json.gz"))
    ug_files = sorted(src.glob(f"{FILE_STEM}.*"))
    if not pages:
        raise PipelineError(f"Sem arquivos page_*.json.gz em {src}")
    if not ug_files:
        raise PipelineError(f"Sem arquivo {FILE_STEM}.* em {src}. Rode o extract (ele baixa os dois).")

    sumary = _read_page(pages[0])["sumary"]
    total_records, total_pages = int(sumary["total_records"]), int(sumary["total_pages"])

    ensure_control_tables(cfg)
    with connect(cfg, autocommit=True) as log_conn:
        api_row = log_conn.execute("SELECT status FROM load.log WHERE load_id = %s AND source = 'api_contratos'",
                                   (load_id,)).fetchone()
        load_log.start(log_conn, load_id, SOURCE, source_path=str(src), total_records_end=total_records,
                       total_pages=total_pages)
        try:
            with connect(cfg) as conn, conn.transaction():
                conn.execute("TRUNCATE raw.contratos")
                rows = _copy_contratos(conn, load_id, pages)
                _copy_ug(conn, load_id, ug_files[0])
                distinct = conn.execute("SELECT count(DISTINCT id) FROM raw.contratos").fetchone()[0]
                complete = len(pages) == total_pages and distinct >= total_records
                set_params(conn, load_id, complete)
                run_sql_folder(conn, "20_stage")
                run_sql_folder(conn, "30_dw")
                counts = {k: v for k, v in read_counts(conn).items() if k in COUNT_COLUMNS}
        except Exception as e:
            load_log.finish(log_conn, load_id, SOURCE, "failed", last_error=f"{type(e).__name__}: {e}"[:1000])
            raise
        if complete:
            status = "completed"
        elif api_row and api_row[0] == "sample":
            status = "sample"
        else:
            status = "partial"
        load_log.finish(log_conn, load_id, SOURCE, status, rows_read=rows, distinct_ids=distinct,
                        dup_ids=rows - distinct, pages_ok=len(pages), **counts)
    log.info("Load %s (%s): %s linhas, %s ids distintos de %s na API, contagens %s",
             load_id, status, rows, distinct, total_records, counts)
    return load_id
