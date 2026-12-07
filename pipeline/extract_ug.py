"""Cadastro de unidades gestoras (S3): cópia byte a byte para raw/<load_id>/unidades_gestoras.<ext>.

Origem, nesta ordem: UG_LOCAL_PATH, UG_URL (link público, sem credencial) ou S3_BUCKET/S3_KEY (boto3).
"""
import logging
import shutil
from pathlib import Path
from urllib.parse import urlparse

import pandas as pd
import requests

from . import load_log
from .config import RAW_DIR, Config, PipelineError
from .http_client import TIMEOUT, make_session

log = logging.getLogger(__name__)
SOURCE = "s3_unidades_gestoras"
FILE_STEM = "unidades_gestoras"


def read_ug(path: Path) -> pd.DataFrame:
    """Lê tudo como texto: zeros à esquerda e códigos nunca viram número."""
    ext = path.suffix.lower()
    if ext == ".csv":
        for enc in ("utf-8-sig", "latin-1"):
            try:  # sep=None descobre se o separador é ',' ou ';'
                return pd.read_csv(path, dtype=str, keep_default_na=False, sep=None, engine="python", encoding=enc)
            except UnicodeDecodeError:
                continue
    if ext in (".xlsx", ".xls"):
        return pd.read_excel(path, dtype=str, keep_default_na=False)
    if ext == ".json":
        return pd.read_json(path, dtype=False).fillna("").astype(str)
    raise PipelineError(f"Formato do cadastro não suportado: {path.name} (use .csv, .xlsx ou .json)")


def _from_url(cfg: Config, dest_dir: Path):
    try:
        r = make_session().get(cfg.ug_url, timeout=TIMEOUT)
        r.raise_for_status()
    except requests.RequestException as e:
        raise PipelineError(f"Não baixou o cadastro de {cfg.ug_url}: {e}. Confira UG_URL e a internet.") from e
    dest = dest_dir / f"{FILE_STEM}{Path(urlparse(cfg.ug_url).path).suffix.lower()}"
    dest.write_bytes(r.content)
    return dest, cfg.ug_url, r.headers.get("ETag", "").strip('"')


def _from_s3(cfg: Config, dest_dir: Path):
    import boto3
    from botocore.exceptions import ClientError, NoCredentialsError

    try:
        obj = boto3.client("s3", region_name=cfg.aws_region).get_object(Bucket=cfg.s3_bucket, Key=cfg.s3_key)
    except NoCredentialsError as e:
        raise PipelineError("Credenciais da AWS não encontradas. Rode `aws configure` ou defina AWS_PROFILE "
                            "(README, seção Credenciais da AWS), ou use UG_URL se o arquivo for público.") from e
    except ClientError as e:
        code = e.response.get("Error", {}).get("Code", "")
        hint = {"AccessDenied": "sua chave não tem leitura nesse bucket/arquivo",
                "NoSuchKey": "o arquivo não existe: confira S3_KEY",
                "NoSuchBucket": "o bucket não existe: confira S3_BUCKET",
                "PermanentRedirect": "região errada: confira AWS_REGION"}.get(code, str(e))
        raise PipelineError(f"S3 s3://{cfg.s3_bucket}/{cfg.s3_key}: {code} — {hint}.") from e
    dest = dest_dir / f"{FILE_STEM}{Path(cfg.s3_key).suffix.lower()}"
    dest.write_bytes(obj["Body"].read())
    return dest, f"s3://{cfg.s3_bucket}/{cfg.s3_key}", obj.get("ETag", "").strip('"')


def extract_ug(cfg: Config, conn, load_id: str, raw_dir: Path = RAW_DIR) -> Path:
    dest_dir = raw_dir / load_id
    dest_dir.mkdir(parents=True, exist_ok=True)
    load_log.start(conn, load_id, SOURCE)
    if cfg.ug_local_path:
        src = Path(cfg.ug_local_path)
        if not src.exists():
            raise PipelineError(f"UG_LOCAL_PATH não existe: {src}")
        dest = dest_dir / f"{FILE_STEM}{src.suffix.lower()}"
        shutil.copyfile(src, dest)
        origin, etag = str(src), "local"
    elif cfg.ug_url:
        dest, origin, etag = _from_url(cfg, dest_dir)
    else:
        dest, origin, etag = _from_s3(cfg, dest_dir)
    rows = len(read_ug(dest))  # lê já aqui para um formato ruim falhar na extração, não no load
    load_log.finish(conn, load_id, SOURCE, "extracted", source_path=origin, source_etag=etag,
                    source_bytes=dest.stat().st_size, rows_read=rows)
    log.info("Unidades gestoras: %s linhas de %s", rows, origin)
    return dest
