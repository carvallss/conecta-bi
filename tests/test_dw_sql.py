"""Integração do DW: stage -> sql/30_dw -> validações 11 a 24 num PostgreSQL real.

Pulado se PG_DB_TEST não estiver no .env. ATENÇÃO: apaga as tabelas do pipeline e o schema dw nesse banco.
"""
import dataclasses
import os
import shutil
from pathlib import Path

import pytest

from pipeline import validate as validate_mod
from pipeline.config import load_config
from pipeline.db import connect
from pipeline.load import load
from tests.conftest import page_body, record, write_page

FIXTURES = Path(__file__).parent / "fixtures"
TABLES = ("load.log, load.page, raw.contratos, raw.unidades_gestoras, stage.contratos, stage.contratos_hist, "
          "stage.unidades_gestoras, stage.rejeicoes")


@pytest.fixture
def db_cfg():
    try:
        cfg = load_config()
    except Exception:
        pytest.skip("sem .env")
    if not os.environ.get("PG_DB_TEST"):
        pytest.skip("PG_DB_TEST não definido")
    cfg = dataclasses.replace(cfg, pg_db=os.environ["PG_DB_TEST"])
    with connect(cfg, autocommit=True) as conn:
        conn.execute(f"DROP TABLE IF EXISTS {TABLES}")
        conn.execute("DROP SCHEMA IF EXISTS dw CASCADE")
    return cfg


def snapshot(tmp_path, load_id, records):
    folder = tmp_path / load_id
    write_page(folder, 1, page_body(1, 1, records))
    shutil.copyfile(FIXTURES / "unidades_gestoras_sample.csv", folder / "unidades_gestoras.csv")
    return folder


def records():
    return [
        record(1, cod_gestora="010001", descricao_situacao="VIGENTE",
               data_termino="2026-12-20T00:00:00.000-03:00"),                       # vence em 15 dias
        record(2, cod_gestora="220001", plain_cpf_cnpj_financiador="41.322.314/0001-98"),  # mesmo fornecedor do 3
        record(3, cod_gestora="220001"),
        record(4, cod_gestora="999999", data_assinatura="2008-01-02T00:00:00.000-03:00"),  # UG fora do cadastro
        record(5, plain_cpf_cnpj_financiador="", data_assinatura="0001-01-01T00:00:00.000-02:34"),
    ]


def q(cfg, sql_text):
    with connect(cfg) as conn:
        return conn.execute(sql_text).fetchall()


def test_dw_load_validations_and_rerun(db_cfg, tmp_path, monkeypatch):
    monkeypatch.setattr(validate_mod, "EVIDENCE_DIR", tmp_path / "evidence")
    s1 = snapshot(tmp_path, "20261205T204740", records())   # data de referência = 05/12/2026

    load(db_cfg, snapshot_dir=str(s1))
    assert q(db_cfg, "SELECT count(*) FROM dw.fato_contrato") == [(5,)]
    assert q(db_cfg, "SELECT sk_ug, ug_encontrada FROM dw.fato_contrato WHERE id_contrato = 4") == [(-1, False)]
    # nome do órgão = título da UG de administração direta (o que a stage escolheu para 220001)
    titulo = q(db_cfg, "SELECT titulo FROM stage.unidades_gestoras WHERE cod_gestora = '220001'")[0][0]
    assert q(db_cfg, "SELECT nome_orgao, nome_orgao_regra FROM dw.dim_ug WHERE cod_gestora = '220001'") == \
        [(titulo, "ug_adm_direta")]
    # documento com e sem pontuação = mesmo fornecedor; documento vazio = membro -1
    assert q(db_cfg, "SELECT count(DISTINCT sk_fornecedor) FROM dw.fato_contrato WHERE id_contrato IN (2, 3)") == [(1,)]
    assert q(db_cfg, "SELECT sk_fornecedor, sk_data_assinatura, no_periodo FROM dw.fato_contrato WHERE id_contrato = 5") == \
        [(-1, -1, False)]
    assert q(db_cfg, "SELECT faixa_vencimento, dias_para_termino FROM dw.fato_contrato WHERE id_contrato = 1") == \
        [("Até 30 dias", 15)]
    assert q(db_cfg, "SELECT faixa_vencimento FROM dw.fato_contrato WHERE id_contrato = 2") == [("Não vigente",)]

    # Reexecução: mesmo resultado, com prova na validação 22.
    load(db_cfg, snapshot_dir=str(s1))
    assert q(db_cfg, "SELECT count(*) FROM dw.fato_contrato") == [(5,)]
    validate_mod.validate(db_cfg, s1.name)
    out = tmp_path / "evidence" / s1.name
    summary = (out / "summary.md").read_text(encoding="utf-8")
    dw_lines = [line for line in summary.splitlines() if "_dw_" in line]
    assert dw_lines and not any("FALHOU" in line for line in dw_lines), summary
    assert "idênticas" in (out / "22_dw_reexecucao.csv").read_text(encoding="utf-8")
