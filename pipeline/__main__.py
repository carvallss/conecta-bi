"""Ponto de entrada: python -m pipeline <comando>."""
import argparse
import logging
import sys

from .config import LOG_DIR, PipelineError


def setup_logging(load_id: str | None = None) -> None:
    handlers = [logging.StreamHandler(sys.stdout)]
    if load_id:
        LOG_DIR.mkdir(exist_ok=True)
        handlers.append(logging.FileHandler(LOG_DIR / f"{load_id}.log", encoding="utf-8"))
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s", handlers=handlers, force=True)


def main(argv=None) -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")  # console do Windows com acentos
    ap = argparse.ArgumentParser(prog="python -m pipeline")
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("check", help="verifica Python, .env, banco, API e cadastro de UGs")
    pr = sub.add_parser("probe", help="testes exploratórios da API")
    pr.add_argument("--pages", type=int, default=50)
    pr.add_argument("--wait", type=float, default=10)
    ex = sub.add_parser("extract", help="baixa API e cadastro de UGs para raw/<load_id>/")
    ex.add_argument("--max-pages", type=int)
    ex.add_argument("--resume", metavar="LOAD_ID")
    ld = sub.add_parser("load", help="carrega raw no banco e roda os SQLs (não chama a API)")
    ld.add_argument("--load-id")
    ld.add_argument("--from-snapshot", metavar="PASTA")
    va = sub.add_parser("validate", help="roda sql/90_validation e salva evidências")
    va.add_argument("--load-id")
    ra = sub.add_parser("run", help="run all = extract + load + validate")
    ra.add_argument("what", choices=["all"])
    ra.add_argument("--max-pages", type=int)
    args = ap.parse_args(argv)

    try:
        if args.cmd == "check":
            setup_logging()
            from .check import check
            return 0 if check() else 1
        if args.cmd == "probe":
            from . import probe
            return probe.main(["--pages", str(args.pages), "--wait", str(args.wait)]) or 0

        from .config import load_config
        cfg = load_config()
        if args.cmd in ("extract", "run"):
            from . import load_log
            from .db import connect, ensure_control_tables
            from .extract_api import extract_api
            from .extract_ug import extract_ug
            load_id = getattr(args, "resume", None) or load_log.new_load_id()
            setup_logging(load_id)
            logging.info("load_id = %s", load_id)
            ensure_control_tables(cfg)
            with connect(cfg, autocommit=True) as conn:
                extract_ug(cfg, conn, load_id)
                status = extract_api(cfg, conn, load_id, max_pages=args.max_pages)
            if args.cmd == "extract":
                return 0 if status in ("extracted", "sample") else 1
            from .load import load
            from .validate import validate
            load(cfg, load_id=load_id)
            return 0 if validate(cfg, load_id) else 1
        if args.cmd == "load":
            from .load import load
            setup_logging(args.load_id)
            load(cfg, load_id=args.load_id, snapshot_dir=args.from_snapshot)
            return 0
        if args.cmd == "validate":
            from .validate import validate
            setup_logging()
            return 0 if validate(cfg, args.load_id) else 1
    except PipelineError as e:
        logging.getLogger().handlers or setup_logging()
        logging.error("%s", e)
        return 1
    except KeyboardInterrupt:
        logging.error("Interrompido. Para continuar a extração: python -m pipeline extract --resume <load_id>")
        return 130
    return 0


if __name__ == "__main__":
    sys.exit(main())
