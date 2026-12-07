"""Cliente HTTP da API. Chama-se http_client (e não http) para não esconder o módulo http do Python."""
import json
import time
from decimal import Decimal

import requests
from requests.adapters import HTTPAdapter
from urllib3.util.retry import Retry

TIMEOUT = (5, 60)  # conectar, ler
USER_AGENT = "conecta-bi-pipeline/1.0"


def make_session() -> requests.Session:
    retry = Retry(total=5, backoff_factor=1, backoff_jitter=0.5, status_forcelist=(429, 500, 502, 503, 504),
                  allowed_methods={"GET"}, respect_retry_after_header=True)
    s = requests.Session()
    s.mount("https://", HTTPAdapter(max_retries=retry))
    s.mount("http://", HTTPAdapter(max_retries=retry))
    s.headers["User-Agent"] = USER_AGENT
    return s


def parse_body(content: bytes):
    """JSON com Decimal no lugar de float; None se não for JSON (a API responde erros com 200 + text/plain)."""
    try:
        return json.loads(content, parse_float=Decimal)
    except ValueError:
        return None


def fetch_page(session: requests.Session, base_url: str, page: int):
    """Devolve (body | None, bytes da resposta, meta). Erros HTTP depois das retentativas viram exceção."""
    t0 = time.perf_counter()
    r = session.get(base_url, params={"page": page}, timeout=TIMEOUT)
    meta = {"http_status": r.status_code, "bytes": len(r.content), "duration_ms": int((time.perf_counter() - t0) * 1000)}
    r.raise_for_status()
    body = parse_body(r.content)
    if body is None:
        meta["error"] = f"resposta não é JSON: {r.text[:120]!r}"
    return body, r.content, meta


def validate_page(body, page: int, total_pages: int):
    """Motivo do problema, ou None se a página está boa."""
    if not isinstance(body, dict) or "sumary" not in body or not isinstance(body.get("data"), list):
        return "resposta sem 'sumary'/'data'"
    s = body["sumary"]
    if str(s.get("current_page")) != str(page):
        return f"current_page={s.get('current_page')} (pedida {page})"
    per_page = int(s.get("records_per_page") or 100)
    n = len(body["data"])
    if page < total_pages and n != per_page:
        return f"{n} registros (esperado {per_page})"
    if page >= total_pages and not 1 <= n <= per_page:
        return f"última página com {n} registros"
    if any(not isinstance(rec, dict) or rec.get("id") is None for rec in body["data"]):
        return "registro sem id"
    return None
