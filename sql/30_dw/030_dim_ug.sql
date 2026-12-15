-- Dimensão UG (com o órgão "achatado" dentro): uma linha por cod_gestora de stage.unidades_gestoras.
-- Versão do cadastro: a do ano mais recente (SCD tipo 1, decidido em 12/12).
--
-- Nome do órgão (o cadastro só traz o código), em ordem de prioridade:
--   1. manual         -> dw.orgao_nome_manual (005_orgao_nome_manual.sql)
--   2. ug_adm_direta  -> título da UG do órgão cujo tipo_administracao está em
--                        dw.param('orgao_tipos_adm_direta'); se houver mais de uma, a de menor cod_gestora
--   3. ug_menor_codigo-> se dw.param('orgao_nome_sem_adm_direta') = 'menor_ug': título da UG de menor
--                        código do órgão (em autarquias/fundações é a própria entidade)
--   4. inferido       -> 'Órgão <cod_orgao>' e nome_orgao_inferido = true
-- Upsert pela chave natural: o sk_ug de cada UG não muda entre cargas.

CREATE TEMP TABLE _orgao ON COMMIT DROP AS
WITH direta AS (
    SELECT DISTINCT ON (cod_orgao) cod_orgao, btrim(titulo) AS titulo
    FROM stage.unidades_gestoras
    WHERE cod_orgao IS NOT NULL
      AND dw.normaliza(tipo_administracao) = ANY (dw.param_lista('orgao_tipos_adm_direta'))
      AND dw.normaliza(titulo) IS NOT NULL
    ORDER BY cod_orgao, cod_gestora
), menor AS (
    SELECT DISTINCT ON (cod_orgao) cod_orgao, btrim(titulo) AS titulo
    FROM stage.unidades_gestoras
    WHERE cod_orgao IS NOT NULL
      AND dw.normaliza(titulo) IS NOT NULL
      AND dw.param('orgao_nome_sem_adm_direta') = 'menor_ug'
    ORDER BY cod_orgao, cod_gestora
)
SELECT o.cod_orgao,
       coalesce(m.nome_orgao, d.titulo, mu.titulo, 'Órgão ' || o.cod_orgao)               AS nome_orgao,
       CASE WHEN m.nome_orgao IS NOT NULL THEN 'manual'
            WHEN d.titulo     IS NOT NULL THEN 'ug_adm_direta'
            WHEN mu.titulo    IS NOT NULL THEN 'ug_menor_codigo'
            ELSE 'inferido' END                                                          AS regra
FROM (SELECT DISTINCT cod_orgao FROM stage.unidades_gestoras WHERE cod_orgao IS NOT NULL) o
LEFT JOIN dw.orgao_nome_manual m ON m.cod_orgao = o.cod_orgao
LEFT JOIN direta d               ON d.cod_orgao = o.cod_orgao
LEFT JOIN menor mu               ON mu.cod_orgao = o.cod_orgao;

INSERT INTO dw.dim_ug AS t (cod_gestora, nome_ug, sigla_ug, cnpj_ug, cod_orgao, nome_orgao, nome_orgao_regra,
                            nome_orgao_inferido, tipo_administracao, tipo_ug, poder, municipio, ano_versao, load_id)
SELECT u.cod_gestora,
       coalesce(nullif(btrim(u.titulo), ''), 'UG ' || u.cod_gestora),
       nullif(btrim(u.sigla), ''),
       nullif(btrim(u.cnpj), ''),
       u.cod_orgao,
       coalesce(o.nome_orgao, 'Órgão não informado no cadastro'),
       coalesce(o.regra, 'inferido'),
       coalesce(o.regra, 'inferido') = 'inferido',
       u.tipo_administracao, u.tipo_ug, u.poder, u.municipio, u.ano,
       current_setting('pipeline.load_id')
FROM stage.unidades_gestoras u
LEFT JOIN _orgao o ON o.cod_orgao = u.cod_orgao
ON CONFLICT (cod_gestora) DO UPDATE SET
    nome_ug = EXCLUDED.nome_ug, sigla_ug = EXCLUDED.sigla_ug, cnpj_ug = EXCLUDED.cnpj_ug,
    cod_orgao = EXCLUDED.cod_orgao, nome_orgao = EXCLUDED.nome_orgao, nome_orgao_regra = EXCLUDED.nome_orgao_regra,
    nome_orgao_inferido = EXCLUDED.nome_orgao_inferido, tipo_administracao = EXCLUDED.tipo_administracao,
    tipo_ug = EXCLUDED.tipo_ug, poder = EXCLUDED.poder, municipio = EXCLUDED.municipio,
    ano_versao = EXCLUDED.ano_versao, load_id = EXCLUDED.load_id
WHERE (t.nome_ug, t.sigla_ug, t.cnpj_ug, t.cod_orgao, t.nome_orgao, t.nome_orgao_regra, t.nome_orgao_inferido,
       t.tipo_administracao, t.tipo_ug, t.poder, t.municipio, t.ano_versao)
      IS DISTINCT FROM
      (EXCLUDED.nome_ug, EXCLUDED.sigla_ug, EXCLUDED.cnpj_ug, EXCLUDED.cod_orgao, EXCLUDED.nome_orgao,
       EXCLUDED.nome_orgao_regra, EXCLUDED.nome_orgao_inferido, EXCLUDED.tipo_administracao, EXCLUDED.tipo_ug,
       EXCLUDED.poder, EXCLUDED.municipio, EXCLUDED.ano_versao);

-- UGs que saíram do cadastro deixam de existir na dimensão (a fato já foi esvaziada em 010).
DELETE FROM dw.dim_ug d
WHERE d.sk_ug <> -1
  AND NOT EXISTS (SELECT 1 FROM stage.unidades_gestoras u WHERE u.cod_gestora = d.cod_gestora);
