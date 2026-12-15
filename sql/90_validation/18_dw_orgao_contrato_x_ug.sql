-- Informativa: o cod_orgao que vem no contrato x o órgão da UG no cadastro (o DW usa o da UG).
-- Na exploração da API, só 69,6% eram iguais. Também mostra como o nome de cada órgão foi obtido.
SELECT 'contratos' AS grupo, 'cod_orgao igual ao da UG' AS item, count(*) AS quantidade
FROM dw.fato_contrato f JOIN dw.dim_ug u ON u.sk_ug = f.sk_ug WHERE f.sk_ug <> -1 AND f.cod_orgao_contrato = u.cod_orgao
UNION ALL
SELECT 'contratos', 'cod_orgao diferente do da UG', count(*)
FROM dw.fato_contrato f JOIN dw.dim_ug u ON u.sk_ug = f.sk_ug WHERE f.sk_ug <> -1 AND f.cod_orgao_contrato IS DISTINCT FROM u.cod_orgao
UNION ALL
SELECT 'contratos', 'sem UG (órgão não encontrado)', count(*) FROM dw.fato_contrato WHERE sk_ug = -1
UNION ALL
SELECT 'orgaos', 'nome via ' || nome_orgao_regra, count(DISTINCT cod_orgao)
FROM dw.dim_ug WHERE sk_ug <> -1 GROUP BY nome_orgao_regra
ORDER BY 1, 2;
