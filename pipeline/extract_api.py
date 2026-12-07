"""Extração da API: cada página vira raw/<load_id>/page_NNNNN.json.gz, gravada uma vez e nunca alterada."""
import gzip
import logging
import os
import time
from pathlib import Path

import requests

from . import load_log
from .config import RAW_DIR, Config, PipelineError
from .http_client import fetch_page, make_session, validate_page

log = logging.getLogger(__name__)
SOURCE = "api_contratos"
CONTENT_ATTEMPTS = 3  # retentativas para 200 com conteúdo inválido (o Retry do urllib3 não vê isso)


def page_path(raw_dir: Path, load_id: str, n: int) -> Path:
    return raw_dir / load_id / f"page_{n:05d}.json.gz"


def is_page_done(path: Path) -> bool:
    # O arquivo só ganha o nome final depois de validado (grava .tmp e renomeia), então existir basta.
    return path.exists()


def _save(path: Path, content: bytes) -> None:
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_bytes(gzip.compress(content))
    os.replace(tmp, path)


def _fetch_valid(session, cfg: Config, page: int, total_pages: int):
    """Busca até CONTENT_ATTEMPTS vezes. Devolve (body, content, meta, erro)."""
    meta, reason = {}, None
    for attempt in range(1, CONTENT_ATTEMPTS + 1):
        try:
            body, content, meta = fetch_page(session, cfg.api_base_url, page)
            reason = meta.get("error") or validate_page(body, page, total_pages)
        except requests.RequestException as e:
            body, content, reason = None, b"", f"{type(e).__name__}: {e}"
        meta["attempts"] = attempt
        if not reason:
            return body, content, meta, None
        log.warning("página %s tentativa %s: %s", page, attempt, reason)
        time.sleep(attempt)
    return None, b"", meta, reason


def _do_page(session, cfg, conn, load_id, page, total_pages, raw_dir) -> bool:
    body, content, meta, reason = _fetch_valid(session, cfg, page, total_pages)
    if reason:
        load_log.page(conn, load_id, page, status="failed", error=reason[:500],
                      **{k: meta.get(k) for k in ("attempts", "http_status", "bytes", "duration_ms")})
        return False
    _save(page_path(raw_dir, load_id, page), content)
    load_log.page(conn, load_id, page, status="ok", records=len(body["data"]), error=None,
                  **{k: meta[k] for k in ("attempts", "http_status", "bytes", "duration_ms")})
    return True


def extract_api(cfg: Config, conn, load_id: str, max_pages: int | None = None,
                session: requests.Session | None = None, raw_dir: Path = RAW_DIR) -> str:
    session = session or make_session()
    (raw_dir / load_id).mkdir(parents=True, exist_ok=True)

    first, _, _, reason = _fetch_valid(session, cfg, 1, total_pages=10**9)
    if reason:
        raise PipelineError(f"A API não respondeu como esperado na página 1: {reason}")
    total_pages = int(first["sumary"]["total_pages"])
    total_start = int(first["sumary"]["total_records"])
    last = min(total_pages, max_pages) if max_pages else total_pages
    load_log.start(conn, load_id, SOURCE, total_records_start=total_start, total_pages=total_pages,
                   source_path=cfg.api_base_url)
    log.info("Extraindo %s de %s páginas (%s contratos na API) para %s", last, total_pages, total_start, raw_dir / load_id)

    failed, skipped, t0 = [], 0, time.perf_counter()
    for p in range(1, last + 1):
        if is_page_done(page_path(raw_dir, load_id, p)):
            skipped += 1
            continue
        if not _do_page(session, cfg, conn, load_id, p, total_pages, raw_dir):
            failed.append(p)
        if p % 50 == 0:
            done = p - skipped
            eta = (time.perf_counter() - t0) / max(done, 1) * (last - p) / 60
            log.info("página %s/%s, ~%.0f min restantes, falhas: %s", p, last, eta, len(failed))
        if cfg.request_delay:
            time.sleep(cfg.request_delay)

    if failed:
        log.info("Tentando de novo %s páginas com falha", len(failed))
        failed = [p for p in failed if not _do_page(session, cfg, conn, load_id, p, total_pages, raw_dir)]

    end, _, _, _ = _fetch_valid(session, cfg, 1, total_pages=10**9)
    total_end = int(end["sumary"]["total_records"]) if end else None
    status = "sample" if max_pages else ("partial" if failed else "extracted")
    load_log.finish(conn, load_id, SOURCE, status, total_records_end=total_end,
                    pages_ok=last - len(failed), pages_failed=len(failed),
                    last_error=f"páginas com falha: {failed[:20]}" if failed else None)
    log.info("Extração %s: %s páginas ok, %s com falha, %s já existiam", status, last - len(failed), len(failed), skipped)
    return status
