-- Rodar UMA vez num banco criado antes de 06/12 (tabelas no public).
-- Move as tabelas para os schemas load, raw e stage sem perder dados. Pode rodar de novo sem efeito.
BEGIN;
CREATE SCHEMA IF NOT EXISTS load;
CREATE SCHEMA IF NOT EXISTS raw;
CREATE SCHEMA IF NOT EXISTS stage;

ALTER TABLE IF EXISTS public.load_log                SET SCHEMA load;
ALTER TABLE IF EXISTS load.load_log                  RENAME TO log;
ALTER TABLE IF EXISTS public.load_page               SET SCHEMA load;
ALTER TABLE IF EXISTS load.load_page                 RENAME TO page;

ALTER TABLE IF EXISTS public.raw_contratos           SET SCHEMA raw;
ALTER TABLE IF EXISTS raw.raw_contratos              RENAME TO contratos;
ALTER TABLE IF EXISTS public.raw_unidades_gestoras   SET SCHEMA raw;
ALTER TABLE IF EXISTS raw.raw_unidades_gestoras      RENAME TO unidades_gestoras;

ALTER TABLE IF EXISTS public.stage_contratos         SET SCHEMA stage;
ALTER TABLE IF EXISTS stage.stage_contratos          RENAME TO contratos;
ALTER TABLE IF EXISTS public.stage_contratos_hist    SET SCHEMA stage;
ALTER TABLE IF EXISTS stage.stage_contratos_hist     RENAME TO contratos_hist;
ALTER TABLE IF EXISTS public.stage_unidades_gestoras SET SCHEMA stage;
ALTER TABLE IF EXISTS stage.stage_unidades_gestoras  RENAME TO unidades_gestoras;
ALTER TABLE IF EXISTS public.stage_rejeicoes         SET SCHEMA stage;
ALTER TABLE IF EXISTS stage.stage_rejeicoes          RENAME TO rejeicoes;
COMMIT;
