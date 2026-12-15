-- expect: 0 rows
-- Toda chave da fato precisa existir na dimensão (lista as órfãs, por coluna).
SELECT 'sk_ug' AS coluna, f.sk_ug AS chave, count(*) AS contratos
FROM dw.fato_contrato f LEFT JOIN dw.dim_ug d ON d.sk_ug = f.sk_ug WHERE d.sk_ug IS NULL GROUP BY 1, 2
UNION ALL
SELECT 'sk_fornecedor', f.sk_fornecedor, count(*)
FROM dw.fato_contrato f LEFT JOIN dw.dim_fornecedor d ON d.sk_fornecedor = f.sk_fornecedor WHERE d.sk_fornecedor IS NULL GROUP BY 1, 2
UNION ALL
SELECT 'sk_classificacao', f.sk_classificacao, count(*)
FROM dw.fato_contrato f LEFT JOIN dw.dim_classificacao d ON d.sk_classificacao = f.sk_classificacao WHERE d.sk_classificacao IS NULL GROUP BY 1, 2
UNION ALL
SELECT 'sk_data_' || x.papel, x.sk, count(*)
FROM dw.fato_contrato f
CROSS JOIN LATERAL (VALUES ('assinatura', f.sk_data_assinatura), ('inicio', f.sk_data_inicio),
                           ('termino', f.sk_data_termino), ('termino_original', f.sk_data_termino_original),
                           ('publicacao', f.sk_data_publicacao)) x(papel, sk)
LEFT JOIN dw.dim_data d ON d.sk_data = x.sk
WHERE d.sk_data IS NULL
GROUP BY 1, 2;
