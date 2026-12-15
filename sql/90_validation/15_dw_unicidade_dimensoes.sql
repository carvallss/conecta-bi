-- expect: 0 rows
-- Chave natural única em cada dimensão. É o que impede o cruzamento de multiplicar contratos e valores.
SELECT 'dim_ug' AS dimensao, cod_gestora AS chave, count(*) AS linhas FROM dw.dim_ug GROUP BY cod_gestora HAVING count(*) > 1
UNION ALL
SELECT 'dim_fornecedor', chave_fornecedor, count(*) FROM dw.dim_fornecedor GROUP BY chave_fornecedor HAVING count(*) > 1
UNION ALL
SELECT 'dim_classificacao', chave, count(*) FROM dw.dim_classificacao GROUP BY chave HAVING count(*) > 1
UNION ALL
SELECT 'dim_data', data::text, count(*) FROM dw.dim_data WHERE data IS NOT NULL GROUP BY data HAVING count(*) > 1;
