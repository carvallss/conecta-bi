import gzip
import json
from pathlib import Path
from unittest.mock import MagicMock

import pytest

from pipeline import extract_api as ex
from pipeline.extract_ug import read_ug
from tests.conftest import page_body, record

FIXTURES = Path(__file__).parent / "fixtures"


class FakeResponse:
    def __init__(self, body, status=200):
        self.status_code = status
        self.content = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.text = self.content.decode(errors="replace")

    def raise_for_status(self):
        pass


class FakeSession:
    """API falsa com `total_pages` páginas; `bad` = páginas que sempre respondem texto (erro em HTTP 200)."""

    def __init__(self, total_pages, bad=()):
        self.total_pages, self.bad, self.calls = total_pages, set(bad), []

    def get(self, url, params, timeout):
        p = params["page"]
        self.calls.append(p)
        if p in self.bad:
            return FakeResponse(b"erro qualquer")
        n = 100 if p < self.total_pages else 7
        return FakeResponse(page_body(p, self.total_pages, [record(p * 1000 + i) for i in range(n)]))


@pytest.fixture(autouse=True)
def no_sleep(monkeypatch):
    monkeypatch.setattr(ex.time, "sleep", lambda s: None)


def test_extracts_all_pages_and_files_are_raw_json(cfg, tmp_path):
    status = ex.extract_api(cfg, MagicMock(), "L1", session=FakeSession(3), raw_dir=tmp_path)
    assert status == "extracted"
    files = sorted((tmp_path / "L1").glob("page_*.json.gz"))
    assert [f.name for f in files] == ["page_00001.json.gz", "page_00002.json.gz", "page_00003.json.gz"]
    assert len(json.loads(gzip.decompress(files[2].read_bytes()))["data"]) == 7


def test_resume_skips_existing_pages_and_overwrites_tmp(cfg, tmp_path):
    folder = tmp_path / "L1"
    folder.mkdir()
    (folder / "page_00001.json.gz").write_bytes(b"ja baixada")
    (folder / "page_00002.json.gz.tmp").write_bytes(b"pela metade")
    s = FakeSession(3)
    ex.extract_api(cfg, MagicMock(), "L1", session=s, raw_dir=tmp_path)
    assert (folder / "page_00001.json.gz").read_bytes() == b"ja baixada"  # não rebaixou
    assert 2 in s.calls and (folder / "page_00002.json.gz").exists()
    assert not (folder / "page_00002.json.gz.tmp").exists()


def test_max_pages_writes_only_n_files(cfg, tmp_path):
    status = ex.extract_api(cfg, MagicMock(), "L1", max_pages=2, session=FakeSession(5), raw_dir=tmp_path)
    assert status == "sample"
    assert len(list((tmp_path / "L1").glob("page_*.json.gz"))) == 2


def test_bad_page_is_marked_failed_and_extraction_continues(cfg, tmp_path):
    s = FakeSession(4, bad={2})
    status = ex.extract_api(cfg, MagicMock(), "L1", session=s, raw_dir=tmp_path)
    assert status == "partial"
    names = {f.name for f in (tmp_path / "L1").glob("page_*.json.gz")}
    assert names == {"page_00001.json.gz", "page_00003.json.gz", "page_00004.json.gz"}
    assert s.calls.count(2) == 2 * ex.CONTENT_ATTEMPTS  # tentativas + nova rodada no fim


def test_read_ug_keeps_leading_zeros():
    df = read_ug(FIXTURES / "unidades_gestoras_sample.csv")
    assert df["codigo"].iloc[0] == "010001"
    assert df["codigoorgao"].iloc[0] == "01000000"
