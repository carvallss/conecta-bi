"""Monta (ou remonta) só o DW a partir da stage que já está no banco, sem precisar da pasta raw/.

Uso (na raiz do repositório, com o .env preenchido):
    python rodar_dw.py                 # usa a última carga completa registrada em load.log
    python rodar_dw.py 20261205T204740 # ou uma carga específica

Roda sql/30_dw/*.sql em ordem, numa única transação: se algo falhar, nada é gravado.
Para gerar a prova de reexecução (validação 22), rode duas vezes e depois:
    python -m pipeline validate --load-id <load_id>
"""
import sys
import time

from pipeline.config import PipelineError, load_config
from pipeline.db import connect, run_sql_folder, set_params


def main() -> int:
    cfg = load_config()
    with connect(cfg) as conn:
        if len(sys.argv) > 1:
            load_id = sys.argv[1]
        else:
            row = conn.execute("SELECT load_id FROM load.log WHERE source = 'stage' AND status = 'completed' "
                               "ORDER BY finished_at DESC NULLS LAST LIMIT 1").fetchone()
            if not row:
                print("Nenhuma carga 'completed' em load.log. Informe o load_id: python rodar_dw.py <load_id>")
                return 1
            load_id = row[0]
        status = conn.execute("SELECT status FROM load.log WHERE source = 'stage' AND load_id = %s "
                              "ORDER BY finished_at DESC NULLS LAST LIMIT 1", (load_id,)).fetchone()
        completa = bool(status and status[0] == "completed")
        print(f"Carga {load_id} (status: {status[0] if status else 'não encontrada em load.log'})")

        t0 = time.perf_counter()
        with conn.transaction():
            set_params(conn, load_id, completa)
            run_sql_folder(conn, "30_dw")
            n, soma = conn.execute("SELECT count(*), sum(valor_contrato) FROM dw.fato_contrato").fetchone()
            pend = conn.execute("SELECT count(*) FROM dw.parametros WHERE status <> 'decidido'").fetchone()[0]
        print(f"DW montado em {time.perf_counter() - t0:.0f} s: {n:,} contratos na fato, valor_contrato = {soma:,.2f}")
        print(f"Parâmetros ainda PENDENTES: {pend} (veja sql/30_dw/000_parametros.sql ou o notebook)")
        print(f"Próximo passo: python -m pipeline validate --load-id {load_id}")
    return 0


if __name__ == "__main__":
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")  # console do Windows com acentos
    try:
        sys.exit(main())
    except PipelineError as e:
        print(f"ERRO: {e}")
        sys.exit(1)
