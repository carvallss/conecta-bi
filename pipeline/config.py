"""Leitura do .env. Credenciais da AWS ficam fora daqui (cadeia padrão do boto3)."""
import os
from dataclasses import dataclass
from pathlib import Path

from dotenv import load_dotenv

ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = ROOT / "raw"
LOG_DIR = ROOT / "logs"
SQL_DIR = ROOT / "sql"
EVIDENCE_DIR = ROOT / "docs" / "evidence"


class PipelineError(Exception):
    """Erro esperado: a mensagem já diz o que corrigir. Mostrado sem traceback."""


@dataclass(frozen=True)
class Config:
    pg_host: str
    pg_port: int
    pg_db: str
    pg_user: str
    pg_password: str
    api_base_url: str
    request_delay: float
    ug_url: str
    s3_bucket: str
    s3_key: str
    aws_region: str
    ug_local_path: str


REQUIRED = ["PG_HOST", "PG_PORT", "PG_DB", "PG_USER", "PG_PASSWORD", "API_BASE_URL"]


def load_config() -> Config:
    load_dotenv(ROOT / ".env")
    env = os.environ
    missing = [k for k in REQUIRED if not env.get(k)]
    local = env.get("UG_LOCAL_PATH", "")
    if not local and not env.get("UG_URL") and not (env.get("S3_BUCKET") and env.get("S3_KEY")):
        missing.append("UG_URL, UG_LOCAL_PATH ou S3_BUCKET + S3_KEY")
    if missing:
        raise PipelineError(
            f"Faltam no .env: {', '.join(missing)}. Copie .env.example para .env e preencha (README, seção Configuração).")
    if local and not Path(local).is_absolute():
        local = str(ROOT / local)
    return Config(
        pg_host=env["PG_HOST"], pg_port=int(env["PG_PORT"]), pg_db=env["PG_DB"],
        pg_user=env["PG_USER"], pg_password=env["PG_PASSWORD"],
        api_base_url=env["API_BASE_URL"], request_delay=float(env.get("REQUEST_DELAY_SECONDS") or 0),
        ug_url=env.get("UG_URL", ""), s3_bucket=env.get("S3_BUCKET", ""), s3_key=env.get("S3_KEY", ""),
        aws_region=env.get("AWS_REGION") or "us-east-1", ug_local_path=local,
    )
