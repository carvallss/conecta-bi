from decimal import Decimal

from pipeline.http_client import parse_body, validate_page
from tests.conftest import page_body, record


def full_page(page, total_pages=3):
    return page_body(page, total_pages, [record(page * 1000 + i) for i in range(100)])


def test_valid_page_passes():
    assert validate_page(full_page(1), 1, 3) is None


def test_short_page_that_is_not_last_fails():
    body = page_body(1, 3, [record(1)])
    assert "registros" in validate_page(body, 1, 3)


def test_last_page_may_be_short():
    assert validate_page(page_body(3, 3, [record(1)]), 3, 3) is None


def test_wrong_current_page_fails():
    assert "current_page" in validate_page(full_page(2), 1, 3)


def test_record_without_id_fails():
    body = full_page(1)
    body["data"][5]["id"] = None
    assert validate_page(body, 1, 3) == "registro sem id"


def test_not_json_or_wrong_shape_fails():
    assert validate_page(None, 1, 3) is not None
    assert validate_page({"erro": "x"}, 1, 3) is not None


def test_parse_body_keeps_decimal_and_rejects_text():
    assert parse_body(b'{"v": 1921.60}')["v"] == Decimal("1921.60")
    assert parse_body(b"data_assinatura_inicio e data_assinatura_fim precisam ser preenchidas") is None
