-- expect: 0 rows
-- Códigos são texto com zeros à esquerda: cod_gestora com 6 dígitos e cod_orgao com 8 (lista os fora do padrão).
SELECT sk_ug, cod_gestora, cod_orgao, nome_ug
FROM dw.dim_ug
WHERE sk_ug <> -1
  AND (cod_gestora !~ '^\d{6}$' OR coalesce(cod_orgao, '') !~ '^\d{8}$');
