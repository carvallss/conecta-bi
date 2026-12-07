"""Roda sql/90_validation e salva cada resultado em docs/evidence/<load_id>/.

Protocolo das consultas:
  - primeira linha `-- expect: 0 rows` -> passa se não voltar nenhuma linha;
  - resultado com coluna `ok` -> passa se todas as linhas tiverem ok = true;
  - senão é informativa.
"""
import csv
import logging

from .config import EVIDENCE_DIR, SQL_DIR
from .db import connect, set_params

log = logging.getLogger(__name__)


def latest_load_id(conn) -> str | None:
    row = conn.execute("SELECT load_id FROM load.log WHERE source = 'stage' AND status <> 'failed' "
                       "ORDER BY finished_at DESC NULLS LAST LIMIT 1").fetchone()
    return row[0] if row else None


def validate(cfg, load_id: str | None = None) -> bool:
    all_ok = True
    with connect(cfg) as conn:
        load_id = load_id or latest_load_id(conn)
        if not load_id:
            log.error("Nenhuma carga encontrada em load.log. Rode o load antes.")
            return False
        out_dir = EVIDENCE_DIR / load_id
        out_dir.mkdir(parents=True, exist_ok=True)
        summary = [f"# Validação da carga {load_id}\n", "| Consulta | Linhas | Resultado |", "|---|---|---|"]
        with conn.transaction():
            set_params(conn, load_id, False)
            for f in sorted((SQL_DIR / "90_validation").glob("*.sql")):
                text = f.read_text(encoding="utf-8")
                cur = conn.execute(text)
                cols = [d.name for d in cur.description]
                rows = cur.fetchall()
                with (out_dir / f"{f.stem}.csv").open("w", newline="", encoding="utf-8") as fh:
                    w = csv.writer(fh)
                    w.writerow(cols)
                    w.writerows(rows)
                if text.startswith("-- expect: 0 rows"):
                    ok = len(rows) == 0
                elif "ok" in cols:
                    i = cols.index("ok")
                    ok = all(r[i] is True for r in rows)
                else:
                    ok = None
                all_ok &= ok is not False
                result = {True: "passou", False: "**FALHOU**", None: "informativa"}[ok]
                summary.append(f"| {f.stem} | {len(rows)} | {result} |")
                log.info("%-28s %s (%s linhas)", f.stem, result, len(rows))
        (out_dir / "summary.md").write_text("\n".join(summary) + "\n", encoding="utf-8")
    log.info("Evidências em %s", out_dir)
    return all_ok
