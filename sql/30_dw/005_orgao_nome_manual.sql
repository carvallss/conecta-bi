-- =====================================================================================
-- DE-PARA MANUAL DE NOMES DE ÓRGÃO — segundo arquivo editável.
-- =====================================================================================
-- O cadastro do S3 não traz o nome do órgão. A regra automática (030_dim_ug.sql) usa o
-- título da UG de administração direta. Quando ela não existir ou o nome não servir,
-- escreva o nome correto aqui: o que estiver nesta lista tem prioridade sobre a regra.
--
-- Como usar: acrescente uma linha  ('<cod_orgao com 8 dígitos>', '<nome>', '<motivo>'),
-- e rode de novo o load. A lista começa vazia de propósito.
-- =====================================================================================

CREATE SCHEMA IF NOT EXISTS dw;

CREATE TABLE IF NOT EXISTS dw.orgao_nome_manual (
    cod_orgao  text PRIMARY KEY CHECK (cod_orgao ~ '^\d{8}$'),
    nome_orgao text NOT NULL,
    observacao text
);

TRUNCATE dw.orgao_nome_manual;

INSERT INTO dw.orgao_nome_manual (cod_orgao, nome_orgao, observacao)
SELECT * FROM (VALUES
        -- ('22000000', 'SECRETARIA DA EDUCAÇÃO', 'exemplo: nome conferido no Portal da Transparência'),
    ('24200004', 'SECRETARIA DA SAÚDE', 'Órgão da Saúde com 21 UGs diretas; a regra automática escolhia um centro odontológico (14/12)'),
    (NULL::text, NULL::text, NULL::text)   -- linha técnica, ignorada; mantenha-a por último
) v(cod_orgao, nome_orgao, observacao)
WHERE cod_orgao IS NOT NULL;
