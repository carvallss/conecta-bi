-- Risco da regra de atualização: contratos cujo conteúdo na raw difere da stage
-- mas com o mesmo updated_at (essas mudanças NÃO entram na stage).
-- Se o número for alto, rever a regra com o Analista de Dados (030_stage_contratos.sql).
WITH raw AS (
    SELECT DISTINCT ON (id) id, payload->>'updated_at' AS upd,
           md5((payload - 'data_auditoria' - 'data_processamento' - 'updated_at')::text) AS row_hash
    FROM raw.contratos ORDER BY id, payload->>'updated_at' DESC NULLS LAST, page DESC
)
SELECT count(*) AS contratos_mudaram_sem_updated_at
FROM raw r JOIN stage.contratos s ON s.id = r.id
WHERE r.row_hash <> s.row_hash
  AND pg_input_is_valid(r.upd, 'timestamptz')
  AND r.upd::timestamptz = s.updated_at;
