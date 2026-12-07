-- Contagem e soma de valor_contrato: raw (deduplicada, sem rejeitados) x stage para os mesmos ids.
-- Diferença na soma vem de contrato que mudou sem updated_at novo (ver 10).
WITH raw AS (
    SELECT DISTINCT ON (id) id, payload->>'valor_contrato' AS v
    FROM raw.contratos ORDER BY id, payload->>'updated_at' DESC NULLS LAST, page DESC
), rej AS (
    SELECT DISTINCT registro_id::bigint AS id FROM stage.rejeicoes
    WHERE load_id = current_setting('pipeline.load_id') AND origem = 'api_contratos'
), r AS (
    SELECT count(*) AS n, sum(NULLIF(v, '')::numeric) AS soma FROM raw WHERE id NOT IN (SELECT id FROM rej)
), s AS (
    SELECT count(*) AS n, sum(valor_contrato) AS soma FROM stage.contratos
    WHERE id IN (SELECT id FROM raw) AND id NOT IN (SELECT id FROM rej)
)
SELECT r.n AS raw_contratos, s.n AS stage_contratos, r.soma AS raw_soma, s.soma AS stage_soma,
       (r.n = s.n AND r.soma IS NOT DISTINCT FROM s.soma) AS ok
FROM r, s;
