-- Contratos sem UG no cadastro: precisam estar TODOS no membro -1 ("Órgão não encontrado"), nem mais nem menos.
-- O número deve bater com a validação 05 (54 contratos na carga 20261205T204740).
WITH esperado AS (
    SELECT count(*) AS n, sum(c.valor_contrato) AS valor, string_agg(DISTINCT c.cod_gestora, ', ') AS ugs
    FROM stage.contratos c LEFT JOIN stage.unidades_gestoras u ON u.cod_gestora = c.cod_gestora
    WHERE u.cod_gestora IS NULL
), dw AS (
    SELECT count(*) AS n, sum(valor_contrato) AS valor FROM dw.fato_contrato WHERE sk_ug = -1
)
SELECT esperado.n AS contratos_sem_ug_stage, dw.n AS contratos_orgao_nao_encontrado_dw,
       esperado.valor AS valor_stage, dw.valor AS valor_dw, esperado.ugs AS ugs_envolvidas,
       (esperado.n = dw.n AND esperado.valor IS NOT DISTINCT FROM dw.valor) AS ok
FROM esperado, dw;
