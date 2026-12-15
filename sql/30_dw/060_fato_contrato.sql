-- Fato de contratos: 1 linha por contrato (versão atual de stage.contratos).
-- Reconstruída inteira a cada carga (a tabela foi esvaziada em 010): a reexecução não duplica nada.
-- LEFT JOIN em todas as dimensões: contrato sem correspondência aponta para o membro -1 e nunca some.

CREATE TEMP TABLE _cfg ON COMMIT DROP AS
SELECT ref                                                                        AS data_referencia,
       dw.param('periodo_inicio')::date                                           AS periodo_inicio,
       coalesce(nullif(dw.param('periodo_fim'), '')::date, ref)                    AS periodo_fim,
       dw.param('calendario_inicio')::date                                        AS cal_ini,
       dw.param('calendario_fim')::date                                           AS cal_fim,
       dw.param_lista('vencimento_faixas_dias')::int[]                            AS faixas,
       (SELECT max(last_seen_load_id) FROM stage.contratos)                       AS ultima_carga_completa
FROM (SELECT coalesce(dw.data_referencia(current_setting('pipeline.load_id')), current_date) AS ref) r;

-- Data -> chave da dim_data (-1 sem data, -2 fora do calendário).
CREATE OR REPLACE FUNCTION pg_temp.sk_data(d date, ini date, fim date) RETURNS int LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE WHEN d IS NULL THEN -1
                WHEN d BETWEEN ini AND fim THEN to_char(d, 'YYYYMMDD')::int
                ELSE -2 END $$;

INSERT INTO dw.fato_contrato (
    id_contrato, num_contrato, descricao_objeto,
    sk_ug, sk_fornecedor, sk_classificacao,
    sk_data_assinatura, sk_data_inicio, sk_data_termino, sk_data_termino_original, sk_data_publicacao,
    valor_contrato, valor_aditivo, valor_atualizado, valor_empenhado, valor_pago,
    dias_para_termino, faixa_vencimento, faixa_vencimento_ordem,
    cod_orgao_contrato, ug_encontrada, no_periodo, presente_ultima_carga, load_id)
SELECT c.id,
       c.num_contrato,
       c.descricao_objeto,
       coalesce(u.sk_ug, -1),
       coalesce(f.sk_fornecedor, -1),
       k.sk_classificacao,
       pg_temp.sk_data(c.data_assinatura,       g.cal_ini, g.cal_fim),
       pg_temp.sk_data(c.data_inicio,           g.cal_ini, g.cal_fim),
       pg_temp.sk_data(c.data_termino,          g.cal_ini, g.cal_fim),
       pg_temp.sk_data(c.data_termino_original, g.cal_ini, g.cal_fim),
       pg_temp.sk_data(c.data_publicacao_doe,   g.cal_ini, g.cal_fim),
       c.valor_contrato,
       c.valor_aditivo,
       c.valor_contrato + coalesce(c.valor_aditivo, 0),
       c.valor_empenhado,
       c.valor_pago,
       v.dias,
       v.faixa,
       v.ordem,
       c.cod_orgao,
       u.sk_ug IS NOT NULL,
       coalesce(c.data_assinatura BETWEEN g.periodo_inicio AND g.periodo_fim, false),
       g.ultima_carga_completa IS NULL OR c.last_seen_load_id = g.ultima_carga_completa,
       current_setting('pipeline.load_id')
FROM stage.contratos c
CROSS JOIN _cfg g
LEFT JOIN dw.dim_ug u          ON u.cod_gestora = c.cod_gestora
LEFT JOIN _forn_contrato fc    ON fc.id = c.id                         -- criada em 040
LEFT JOIN dw.dim_fornecedor f  ON f.chave_fornecedor = fc.chave
JOIN dw.dim_classificacao k    ON k.chave = concat_ws('|',
        coalesce(nullif(btrim(c.modalidade), ''), '(não informado)'),
        coalesce(nullif(btrim(c.tipo), ''),       '(não informado)'),
        coalesce(nullif(btrim(c.situacao), ''),   '(não informado)'),
        coalesce(nullif(btrim(c.categoria), ''),  '(não informado)'))
CROSS JOIN LATERAL (
    -- Faixa de vencimento pronta para o painel. Ex. com faixas 30;60;90:
    -- "Até 30 dias", "31 a 60 dias", "61 a 90 dias", "Mais de 90 dias", "Já terminou",
    -- "Sem data de término" e "Não vigente".
    SELECT d.dias,
           CASE WHEN NOT k.vigente          THEN 'Não vigente'
                WHEN d.dias IS NULL         THEN 'Sem data de término'
                WHEN d.dias < 0             THEN 'Já terminou'
                WHEN b.i = 1                THEN 'Até ' || g.faixas[1] || ' dias'
                WHEN b.i IS NOT NULL        THEN (g.faixas[b.i - 1] + 1) || ' a ' || g.faixas[b.i] || ' dias'
                ELSE 'Mais de ' || g.faixas[cardinality(g.faixas)] || ' dias' END AS faixa,
           CASE WHEN NOT k.vigente          THEN 99
                WHEN d.dias IS NULL         THEN 98
                WHEN d.dias < 0             THEN 0
                WHEN b.i IS NOT NULL        THEN b.i
                ELSE cardinality(g.faixas) + 1 END                               AS ordem
    FROM (SELECT c.data_termino - g.data_referencia AS dias) d
    LEFT JOIN LATERAL (SELECT min(i) AS i FROM unnest(g.faixas) WITH ORDINALITY x(lim, i)
                       WHERE d.dias >= 0 AND d.dias <= x.lim) b ON true
) v;
