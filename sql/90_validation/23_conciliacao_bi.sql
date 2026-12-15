-- Conciliação com o Power BI: números de referência que o painel precisa mostrar, todos no recorte do período
-- (no_periodo = true), exceto quando a coluna "recorte" diz "total geral". O Analista de BI compara cada linha
-- com o visual correspondente e guarda o print junto com este CSV.
WITH f AS (SELECT * FROM dw.fato_contrato)
SELECT * FROM (
    SELECT 1 AS ordem, 1 AS posicao, 'Valor total contratado' AS indicador, 'período' AS recorte, '' AS item,
           count(*) AS contratos, sum(valor_contrato) AS valor_contratado
    FROM f WHERE no_periodo
    UNION ALL
    SELECT 2, 1, 'Valor total contratado', 'total geral', '', count(*), sum(valor_contrato) FROM f
    UNION ALL
    SELECT * FROM (SELECT 3, row_number() OVER (ORDER BY sum(f.valor_contrato) DESC NULLS LAST)::int, 'Top 10 órgãos por valor', 'período', u.nome_orgao, count(*), sum(f.valor_contrato)
                   FROM f JOIN dw.dim_ug u ON u.sk_ug = f.sk_ug WHERE f.no_periodo
                   GROUP BY u.nome_orgao ORDER BY 2 LIMIT 10) o
    UNION ALL
    SELECT * FROM (SELECT 4, row_number() OVER (ORDER BY sum(f.valor_contrato) DESC NULLS LAST)::int, 'Top 10 fornecedores por valor', 'período', fo.nome_fornecedor || ' [' || fo.chave_fornecedor || ']',
                          count(*), sum(f.valor_contrato)
                   FROM f JOIN dw.dim_fornecedor fo ON fo.sk_fornecedor = f.sk_fornecedor WHERE f.no_periodo
                   GROUP BY fo.nome_fornecedor, fo.chave_fornecedor ORDER BY 2 LIMIT 10) v
    UNION ALL
    SELECT * FROM (SELECT 5, row_number() OVER (ORDER BY count(*) DESC, sum(f.valor_contrato) DESC NULLS LAST)::int, 'Top 10 fornecedores por quantidade', 'período', fo.nome_fornecedor || ' [' || fo.chave_fornecedor || ']',
                          count(*), sum(f.valor_contrato)
                   FROM f JOIN dw.dim_fornecedor fo ON fo.sk_fornecedor = f.sk_fornecedor WHERE f.no_periodo
                   GROUP BY fo.nome_fornecedor, fo.chave_fornecedor ORDER BY 2 LIMIT 10) q
    UNION ALL
    SELECT 6, d.ano, 'Evolução por ano de assinatura', 'período', d.ano::text, count(*), sum(f.valor_contrato)
    FROM f JOIN dw.dim_data d ON d.sk_data = f.sk_data_assinatura WHERE f.no_periodo GROUP BY d.ano
    UNION ALL
    SELECT 7, faixa_vencimento_ordem, 'Contratos por faixa de vencimento', 'total geral', faixa_vencimento, count(*), sum(valor_contrato)
    FROM f GROUP BY faixa_vencimento, faixa_vencimento_ordem
    UNION ALL
    SELECT 8, 1, 'Contratos sem órgão no cadastro', 'período', '', count(*), sum(valor_contrato) FROM f WHERE NOT ug_encontrada AND no_periodo
    UNION ALL
    SELECT 9, 1, 'Contratos sem órgão no cadastro', 'total geral', '', count(*), sum(valor_contrato) FROM f WHERE NOT ug_encontrada
) r
ORDER BY ordem, posicao;
