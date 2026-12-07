-- Contratos cuja cod_gestora não existe no cadastro (irão para "Unidade/Órgão não encontrado" no DW).
SELECT c.cod_gestora, c.cod_orgao, count(*) AS contratos, sum(c.valor_contrato) AS valor,
       min(c.data_assinatura) AS primeira_assinatura, max(c.data_assinatura) AS ultima_assinatura
FROM stage.contratos c LEFT JOIN stage.unidades_gestoras u ON u.cod_gestora = c.cod_gestora
WHERE u.cod_gestora IS NULL
GROUP BY c.cod_gestora, c.cod_orgao
ORDER BY contratos DESC;
