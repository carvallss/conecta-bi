"""Verifica o ambiente antes de rodar: cada item mostra [OK] ou [FALHOU] com o que corrigir."""
import sys
from pathlib import Path

import requests

from .config import LOG_DIR, RAW_DIR, PipelineError, load_config
from .http_client import fetch_page, make_session, validate_page


def _item(ok: bool, label: str, detail: str = "") -> bool:
    print(f"[{'OK' if ok else 'FALHOU'}] {label}{(' — ' + detail) if detail else ''}")
    return ok


def check() -> bool:
    results = [_item(sys.version_info >= (3, 11), "Python 3.11+", sys.version.split()[0])]
    try:
        cfg = load_config()
        results.append(_item(True, ".env completo"))
    except PipelineError as e:
        _item(False, ".env", str(e))
        return False

    try:
        from .db import connect
        with connect(cfg, autocommit=True) as conn:
            v = conn.execute("SHOW server_version").fetchone()[0]
            ok = int(v.split(".")[0]) >= 16
            results.append(_item(ok, "PostgreSQL", f"versão {v}" + ("" if ok else " (precisa 16+: os SQLs usam pg_input_is_valid)")))
    except PipelineError as e:
        results.append(_item(False, "PostgreSQL", str(e)))

    try:
        body, _, meta = fetch_page(make_session(), cfg.api_base_url, 1)
        reason = meta.get("error") or validate_page(body, 1, 10**9)
        detail = reason or f"{body['sumary']['total_records']} contratos, {meta['duration_ms']} ms"
        results.append(_item(reason is None, "API de contratos", detail))
    except requests.RequestException as e:
        results.append(_item(False, "API de contratos", f"{type(e).__name__}: {e}. Confira a internet e API_BASE_URL."))

    if cfg.ug_local_path:
        p = Path(cfg.ug_local_path)
        results.append(_item(p.exists(), "Cadastro de UGs (arquivo local)", str(p)))
    elif cfg.ug_url:
        try:
            r = make_session().head(cfg.ug_url, timeout=(5, 30))
            results.append(_item(r.ok, "Cadastro de UGs (URL)", f"HTTP {r.status_code}, {r.headers.get('Content-Length')} bytes"))
        except requests.RequestException as e:
            results.append(_item(False, "Cadastro de UGs (URL)", f"{e}. Confira UG_URL."))
    else:
        try:
            import boto3
            from botocore.exceptions import BotoCoreError, ClientError
            head = boto3.client("s3", region_name=cfg.aws_region).head_object(Bucket=cfg.s3_bucket, Key=cfg.s3_key)
            results.append(_item(True, "Cadastro de UGs (S3)", f"{head['ContentLength']} bytes"))
        except (BotoCoreError, ClientError) as e:
            results.append(_item(False, "Cadastro de UGs (S3)",
                                 f"{e}. Rode `aws configure` e confira S3_BUCKET/S3_KEY/AWS_REGION."))

    for d in (RAW_DIR, LOG_DIR):
        try:
            d.mkdir(exist_ok=True)
            (d / ".write_test").write_text("ok")
            (d / ".write_test").unlink()
            results.append(_item(True, f"Pasta {d.name}/ gravável"))
        except OSError as e:
            results.append(_item(False, f"Pasta {d.name}/", str(e)))
    return all(results)
