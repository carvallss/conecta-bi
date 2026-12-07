"""Integração: load + SQLs da stage + validações num PostgreSQL real.

Pulado se PG_DB_TEST não estiver no .env. ATENÇÃO: apaga as tabelas do pipeline nesse banco.
"""
import dataclasses
import os
import shutil
from decimal import Decimal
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
    return cfg


def snapshot(tmp_path, load_id, records):
    folder = tmp_path / load_id
    write_page(folder, 1, page_body(1, 1, records))
    shutil.copyfile(FIXTURES / "unidades_gestoras_sample.csv", folder / "unidades_gestoras.csv")
    return folder


def base_records():
    return [record(1, cod_gestora="010001"),             # UG com 2 versões (2025, 2026)
            record(2, valor="abc"),                      # rejeitado: valor não numérico
            record(3, cod_gestora="999999"),             # UG fora do cadastro
            record(4, valor="10.1234", cod_gestora="241311")]


def log_row(cfg, load_id):
    with connect(cfg) as conn:
        cur = conn.execute("SELECT * FROM load.log WHERE load_id = %s AND source = 'stage'", (load_id,))
        return dict(zip([d.name for d in cur.description], cur.fetchone()))


def test_load_rules_rerun_and_update(db_cfg, tmp_path, monkeypatch):
    monkeypatch.setattr(validate_mod, "EVIDENCE_DIR", tmp_path / "evidence")
    s1 = snapshot(tmp_path, "20260101T000000", base_records())

    load(db_cfg, snapshot_dir=str(s1))
    first = log_row(db_cfg, s1.name)
    assert first["status"] == "completed"
    assert (first["inserted"], first["rejected"]) == (3, 1)
    assert (first["ug_lidas"], first["ug_unicas"], first["ug_versoes_antigas"], first["ug_duplicadas"]) == (5, 3, 1, 1)

    with connect(db_cfg) as conn:
        row = conn.execute("SELECT cod_gestora, data_publicacao_doe, data_assinatura FROM stage.contratos WHERE id = 1").fetchone()
        assert row[0] == "010001" and row[1] is None and str(row[2]) == "2024-03-04"
        assert conn.execute("SELECT valor_contrato FROM stage.contratos WHERE id = 4").fetchone()[0] == Decimal("10.1234")
        motivos = {m for (m,) in conn.execute("SELECT motivo FROM stage.rejeicoes")}
        assert {"valor_nao_numerico", "ug_duplicada"} <= motivos
        ug = conn.execute("SELECT titulo, ano FROM stage.unidades_gestoras WHERE cod_gestora = '010001'").fetchone()
        assert ug == ("ASSEMBLEIA LEGISLATIVA", 2026)  # versão do maior ano
        assert conn.execute("SELECT titulo FROM stage.unidades_gestoras WHERE cod_gestora = '241311'").fetchone()[0] == "UNIDADE 241311"

    # Reexecução sobre os mesmos arquivos: nada muda.
    load(db_cfg, snapshot_dir=str(s1))
    again = log_row(db_cfg, s1.name)
    assert (again["inserted"], again["updated"], again["hist_new"]) == (0, 0, 0)

    # Nova carga: contrato 1 mudou com updated_at mais novo; contrato 3 mudou SEM updated_at novo.
    recs = base_records()
    recs[0] = record(1, valor="5000.00", cod_gestora="010001", updated="2026-12-05T10:00:00.000-03:00")
    recs[2] = record(3, valor="7.77", cod_gestora="999999")
    s2 = snapshot(tmp_path, "20260102T000000", recs)
    load(db_cfg, snapshot_dir=str(s2))
    second = log_row(db_cfg, s2.name)
    assert (second["inserted"], second["updated"], second["hist_new"]) == (0, 1, 1)
    with connect(db_cfg) as conn:
        assert conn.execute("SELECT valor_contrato FROM stage.contratos WHERE id = 1").fetchone()[0] == Decimal("5000.00")
        assert conn.execute("SELECT valor_contrato FROM stage.contratos WHERE id = 3").fetchone()[0] == Decimal("1921.6")

    assert validate_mod.validate(db_cfg, s2.name) is False  # 03 acusa a mudança do contrato 3
    out = (tmp_path / "evidence" / s2.name)
    assert (out / "10_hash_sem_updated_at.csv").read_text(encoding="utf-8").splitlines()[1] == "1"
    assert "FALHOU" in (out / "summary.md").read_text(encoding="utf-8")
