"""Testes exploratórios da API de contratos (etapa 1 do enunciado: Exploração).

Uso: python -m pipeline probe [--pages 50] [--wait 10]
Acrescenta o resultado em docs/api_exploration.md.
"""
import argparse
import statistics
import time
from datetime import datetime, timezone
from pathlib import Path

import requests

BASE_URL = "https://api-dados-abertos.cearatransparente.ce.gov.br/transparencia/contratos/contratos"
OUT = Path(__file__).resolve().parent.parent / "docs" / "api_exploration.md"

session = requests.Session()
session.headers["User-Agent"] = "conecta-bi-probe/0.1"


def fetch(page, **params):
    t0 = time.perf_counter()
    r = session.get(BASE_URL, params={"page": page, **params}, timeout=(5, 60))
    secs = time.perf_counter() - t0
    try:
        body = r.json() if r.ok else None
    except ValueError:  # 200 com corpo que não é JSON
        body = None
    return r, secs, body


def describe(r):
    return f"{r.headers.get('Content-Type')} `{r.text[:60].strip()!r}`"


def ids(body):
    return [rec["id"] for rec in body["data"]] if body else []


def is_sorted(xs, reverse=False):
    return xs == sorted(xs, reverse=reverse)


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--pages", type=int, default=50)
    ap.add_argument("--wait", type=float, default=10, help="minutos entre as duas leituras de ordem")
    args = ap.parse_args(argv)

    started = datetime.now(timezone.utc)
    out = [f"\n## Probe executado em {started:%Y-%m-%d %H:%M} UTC\n"]

    # 1. Cabeçalhos e totais
    r, _, body = fetch(1)
    s = body["sumary"]
    total_pages, total_records = int(s["total_pages"]), int(s["total_records"])
    interesting = {k: v for k, v in r.headers.items()
                   if any(w in k.lower() for w in ("rate", "retry", "limit", "encoding", "cache", "server"))}
    out += ["### 1. Totais e cabeçalhos",
            f"- total_records: **{total_records}**, total_pages: **{total_pages}**, records_per_page: {s['records_per_page']}",
            f"- Cabeçalhos relevantes: `{interesting}`", ""]

    # 2. Tempo por página e ordenação
    durations, statuses, sizes, page_ids, page_upd, problems = [], {}, [], [], [], []
    for p in range(1, args.pages + 1):
        r, secs, b = fetch(p)
        durations.append(secs)
        statuses[r.status_code] = statuses.get(r.status_code, 0) + 1
        sizes.append(len(r.content))
        if b is None:
            problems.append(f"página {p}: HTTP {r.status_code} sem JSON: {describe(r)}")
            continue
        if str(b["sumary"]["current_page"]) != str(p):
            problems.append(f"página {p}: current_page={b['sumary']['current_page']}")
        if len(b["data"]) != 100:
            problems.append(f"página {p}: {len(b['data'])} registros")
        page_ids.append(ids(b))
        page_upd.append([rec.get("updated_at") for rec in b["data"]])
    avg = statistics.mean(durations)
    p95 = sorted(durations)[int(len(durations) * 0.95) - 1]
    est_h = avg * total_pages / 3600
    flat_ids = [i for page in page_ids for i in page]
    flat_upd = [u for page in page_upd for u in page if u]
    out += [f"### 2. Tempo de {args.pages} páginas sequenciais",
            f"- Média: **{avg:.2f} s**, p95: {p95:.2f} s, mín: {min(durations):.2f} s, máx: {max(durations):.2f} s",
            f"- Tamanho médio (bytes recebidos): {statistics.mean(sizes)/1024:.0f} KB",
            f"- Status HTTP: {statuses}",
            f"- **Estimativa da carga completa ({total_pages} páginas): {est_h:.1f} h**",
            f"- Problemas de validação: {problems or 'nenhum'}",
            f"- `id`s distintos / lidos: {len(set(flat_ids))} / {len(flat_ids)}",
            f"- `id` crescente dentro de cada página: {all(is_sorted(x) for x in page_ids)}; "
            f"decrescente: {all(is_sorted(x, True) for x in page_ids)}",
            f"- `id` ordenado entre páginas (crescente/decrescente): {is_sorted(flat_ids)} / {is_sorted(flat_ids, True)}",
            f"- `updated_at` ordenado (crescente/decrescente): {is_sorted(flat_upd)} / {is_sorted(flat_upd, True)}",
            f"- Primeiros ids da página 1: {page_ids[0][:5] if page_ids else '-'}", ""]

    # 3. Parâmetros
    base_first = page_ids[0][:3] if page_ids else None
    variants = [{"sort": "id"}, {"order": "asc"}, {"order": "desc"}, {"sort": "id", "order": "asc"},
                {"per_page": 500}, {"page_size": 500}, {"limit": 500},
                {"data_inicio": "2024-01-01"}, {"data_assinatura_inicio": "2024-01-01"},
                {"ano": 2024}, {"updated_at": "2026-12-01"}]
    out += ["### 3. Parâmetros testados (comparados com a página 1 sem parâmetros)",
            "| Parâmetros | HTTP | registros | total_records | 3 primeiros ids | Efeito? |", "|---|---|---|---|---|---|"]
    for v in variants:
        r, _, b = fetch(1, **v)
        if b is None:
            out.append(f"| `{v}` | {r.status_code} | - | - | - | não-JSON: {describe(r)} |")
            continue
        first = ids(b)[:3]
        effect = first != base_first or len(b["data"]) != 100 or int(b["sumary"]["total_records"]) != total_records
        out.append(f"| `{v}` | {r.status_code} | {len(b['data'])} | {b['sumary']['total_records']} | {first} | "
                   f"{'**sim**' if effect else 'não'} |")
    out.append("")

    # 4. Estabilidade da ordem
    probe_pages = [1, total_pages // 2, total_pages]
    before = {p: ids(fetch(p)[2]) for p in probe_pages}
    print(f"Aguardando {args.wait} min para a segunda leitura...", flush=True)
    time.sleep(args.wait * 60)
    r, _, b = fetch(1)
    total_after = int(b["sumary"]["total_records"])
    after = {p: ids(fetch(p)[2]) for p in probe_pages}
    out += [f"### 4. Estabilidade da ordem (intervalo de {args.wait} min)",
            f"- total_records antes/depois: {total_records} / {total_after}"]
    for p in probe_pages:
        same = before[p] == after[p]
        diff = len(set(before[p]) ^ set(after[p]))
        out.append(f"- Página {p}: lista idêntica = **{same}**, ids diferentes = {diff}")
    out.append("")

    text = "\n".join(out)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    if not OUT.exists():
        OUT.write_text("# Exploração da API de contratos\n", encoding="utf-8")
    with OUT.open("a", encoding="utf-8") as f:
        f.write(text)
    print(text)


if __name__ == "__main__":
    main()
