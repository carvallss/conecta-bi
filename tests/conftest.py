import gzip
import json

import pytest

from pipeline.config import Config


def record(id_, valor="1921.6", updated="2026-11-16T17:12:42.709-03:00", cod_gestora="220001", **extra):
    rec = {"id": id_, "cod_orgao": "22000000", "cod_gestora": cod_gestora, "num_contrato": "02/2024",
           "descricao_objeto": "AQUISIÇÃO DE MATERIAL", "descricao_modalidade": "DISPENSA",
           "descricao_tipo": "CONTRATO", "descricao_situacao": "VENCIDO", "categoria": "Compras",
           "descricao_nome_credor": "F & L COMERCIO", "plain_cpf_cnpj_financiador": "41322314000198",
           "valor_contrato": valor, "calculated_valor_aditivo": "0.0", "calculated_valor_empenhado": valor,
           "calculated_valor_pago": valor, "data_assinatura": "2024-03-04T00:00:00.000-03:00",
           "data_inicio": "2024-03-13T00:00:00.000-03:00", "data_termino": "2025-03-13T00:00:00.000-03:00",
           "data_termino_original": "2025-03-13T00:00:00.000-03:00",
           "data_publicacao_doe": "0001-01-01T00:00:00.000-02:34", "data_auditoria": "2026-11-16",
           "updated_at": updated}
    rec.update(extra)
    return rec


def page_body(page, total_pages, records, per_page=100):
    total = (total_pages - 1) * per_page + (len(records) if page == total_pages else per_page)
    return {"sumary": {"total_pages": total_pages, "current_page": str(page), "total_records": total,
                       "records_per_page": per_page}, "data": records}


def write_page(folder, page, body):
    folder.mkdir(parents=True, exist_ok=True)
    (folder / f"page_{page:05d}.json.gz").write_bytes(gzip.compress(json.dumps(body).encode()))


@pytest.fixture
def cfg():
    return Config(pg_host="localhost", pg_port=5432, pg_db="x", pg_user="x", pg_password="x",
                  api_base_url="https://api.test/contratos", request_delay=0, s3_bucket="", s3_key="",
                  aws_region="us-east-1", ug_url="", ug_local_path="")
