-- Duplicidade no cadastro: versões por ano (esperado: até 5 por UG) e códigos repetidos no mesmo ano (rejeitados).
SELECT 'versoes_por_ug' AS verificacao, versoes::text AS detalhe, count(*) AS ugs
FROM (SELECT btrim(codigo) AS c, count(*) AS versoes FROM raw.unidades_gestoras GROUP BY 1) v
GROUP BY versoes
UNION ALL
SELECT 'rejeitada: ' || motivo, valor_bruto, 1
FROM stage.rejeicoes
WHERE load_id = current_setting('pipeline.load_id') AND origem = 's3_unidades_gestoras'
ORDER BY 1, 2;
