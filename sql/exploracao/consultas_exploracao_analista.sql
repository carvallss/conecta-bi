-- =====================================================================
-- Consultas de exploração do Analista de Dados (Projeto 01, Etapa 2)
-- Banco conecta_bi (PostgreSQL 16+). Só leitura: nenhuma consulta altera dados.
-- Esta pasta NÃO é executada pelo pipeline. Use no DBeaver (selecione o bloco e Ctrl+Enter)
-- ou no notebook notebooks/etapa2_dw_validacao.ipynb, que lê os blocos pelo marcador "-- [id]".
-- Objetivo: confirmar os parâmetros PENDENTES de sql/30_dw/000_parametros.sql.
-- =====================================================================

-- [0] Cargas registradas (use só dados de cargas completed)
SELECT load_id, source, status, started_at, finished_at, inserted, updated, rejected
FROM load.log
ORDER BY started_at DESC
LIMIT 10;

-- [1] Visão geral da stage (carga real: 636.305 contratos e R$ 123.449.621.470,24)
SELECT count(*)                                        AS contratos,
       sum(valor_contrato)                             AS soma_valor_contrato,
       min(data_assinatura)                            AS primeira_assinatura,
       max(data_assinatura)                            AS ultima_assinatura,
       count(*) FILTER (WHERE data_assinatura IS NULL) AS sem_data_assinatura,
       count(*) FILTER (WHERE data_termino IS NULL)    AS sem_data_termino
FROM stage.contratos;

-- [2] Período de análise: contratos e valor por ano de assinatura
SELECT extract(year FROM data_assinatura)::int AS ano_assinatura,
       count(*)                                AS contratos,
       sum(valor_contrato)                     AS valor_contratado
FROM stage.contratos
GROUP BY 1
ORDER BY 1;

-- [3a] doc_credor: quantos dígitos? (11 = CPF, 14 = CNPJ)
SELECT length(regexp_replace(coalesce(doc_credor, ''), '\D', '', 'g')) AS qtd_digitos,
       count(*)                                                       AS contratos
FROM stage.contratos
GROUP BY 1
ORDER BY 2 DESC;

-- [3b] doc_credor x nome_credor: amostra dos pares mais frequentes
SELECT nome_credor, doc_credor, count(*) AS contratos
FROM stage.contratos
GROUP BY 1, 2
ORDER BY 3 DESC
LIMIT 30;

-- [3c] Um mesmo documento aparece com quantos nomes? (critério: a grande maioria com 1 nome)
SELECT qtd_nomes, count(*) AS documentos
FROM (SELECT regexp_replace(doc_credor, '\D', '', 'g') AS doc,
             count(DISTINCT upper(btrim(nome_credor))) AS qtd_nomes
      FROM stage.contratos
      WHERE regexp_replace(coalesce(doc_credor, ''), '\D', '', 'g') <> ''
      GROUP BY 1) t
GROUP BY qtd_nomes
ORDER BY qtd_nomes;

-- [3d] Contratos sem documento do credor
SELECT count(*) FILTER (WHERE regexp_replace(coalesce(doc_credor, ''), '\D', '', 'g') = '') AS sem_documento,
       count(*)                                                                            AS total
FROM stage.contratos;

-- [4] Relação entre os valores (critério do valor_pago: pago <= empenhado <= contrato + aditivo)
SELECT count(*)                                                                         AS contratos,
       sum(valor_contrato)                                                              AS soma_contrato,
       sum(valor_aditivo)                                                               AS soma_aditivo,
       sum(valor_empenhado)                                                             AS soma_empenhado,
       sum(valor_pago)                                                                  AS soma_pago,
       count(*) FILTER (WHERE valor_pago > valor_empenhado)                             AS pago_maior_que_empenhado,
       count(*) FILTER (WHERE valor_empenhado > valor_contrato + coalesce(valor_aditivo, 0)) AS empenhado_maior_que_contrato_mais_aditivo,
       count(*) FILTER (WHERE valor_pago > valor_contrato + coalesce(valor_aditivo, 0)) AS pago_maior_que_contrato_mais_aditivo,
       count(*) FILTER (WHERE least(valor_contrato, valor_aditivo, valor_empenhado, valor_pago) < 0) AS algum_valor_negativo
FROM stage.contratos;

-- [4b] Amostra de contratos com aditivo: o valor_contrato já inclui o aditivo? (comparar com o Portal da Transparência)
SELECT id, num_contrato, valor_contrato, valor_aditivo, valor_empenhado, valor_pago,
       data_termino_original, data_termino
FROM stage.contratos
WHERE valor_aditivo > 0
ORDER BY valor_aditivo DESC
LIMIT 20;

-- [5a] Valores de tipo_administracao no cadastro de UGs (define o parâmetro orgao_tipos_adm_direta)
SELECT tipo_administracao, count(*) AS ugs
FROM stage.unidades_gestoras
GROUP BY 1
ORDER BY 2 DESC;

-- [5b] Quantas UGs de administração direta cada órgão tem? Ideal: exatamente 1.
--      Troque 'DIRETA' pelo valor certo encontrado em [5a]. A comparação é exata (INDIRETA não conta).
SELECT qtd_ugs_diretas, count(*) AS orgaos
FROM (SELECT cod_orgao,
             count(*) FILTER (WHERE upper(btrim(tipo_administracao)) = 'DIRETA') AS qtd_ugs_diretas
      FROM stage.unidades_gestoras
      GROUP BY cod_orgao) t
GROUP BY qtd_ugs_diretas
ORDER BY qtd_ugs_diretas;

-- [5c] Alternativa: órgãos que têm uma UG com código terminado em "0001"
SELECT count(DISTINCT cod_orgao)                                         AS orgaos_total,
       count(DISTINCT cod_orgao) FILTER (WHERE cod_gestora LIKE '%0001') AS orgaos_com_ug_0001
FROM stage.unidades_gestoras;

-- [5d] Lista para conferir a olho: órgão, UGs e tipo de administração
SELECT cod_orgao, cod_gestora, sigla, titulo, tipo_administracao
FROM stage.unidades_gestoras
ORDER BY cod_orgao, cod_gestora
LIMIT 200;

-- [6] cod_orgao do contrato x cod_orgao da UG
SELECT count(*)                                           AS contratos,
       count(*) FILTER (WHERE u.cod_gestora IS NULL)      AS sem_ug,
       count(*) FILTER (WHERE c.cod_orgao = u.cod_orgao)  AS orgao_igual,
       count(*) FILTER (WHERE c.cod_orgao <> u.cod_orgao) AS orgao_diferente
FROM stage.contratos c
LEFT JOIN stage.unidades_gestoras u ON u.cod_gestora = c.cod_gestora;

-- [7] Valores de situacao (define o parâmetro situacoes_vigentes)
SELECT situacao, count(*) AS contratos,
       count(*) FILTER (WHERE data_termino >= current_date) AS com_termino_futuro
FROM stage.contratos
GROUP BY 1
ORDER BY 2 DESC;

-- [7b] Valores de modalidade, tipo e categoria (viram a dim_classificacao)
SELECT 'modalidade' AS coluna, modalidade AS valor, count(*) AS contratos FROM stage.contratos GROUP BY 2
UNION ALL SELECT 'tipo', tipo, count(*) FROM stage.contratos GROUP BY 2
UNION ALL SELECT 'categoria', categoria, count(*) FROM stage.contratos GROUP BY 2
ORDER BY 1, 3 DESC;

-- [8] Vencimentos: quantos contratos terminam nos próximos 30/60/90 dias (todas as situações)
SELECT count(*) FILTER (WHERE data_termino BETWEEN current_date AND current_date + 30) AS ate_30_dias,
       count(*) FILTER (WHERE data_termino BETWEEN current_date AND current_date + 60) AS ate_60_dias,
       count(*) FILTER (WHERE data_termino BETWEEN current_date AND current_date + 90) AS ate_90_dias,
       count(*) FILTER (WHERE data_termino <  current_date)                           AS ja_terminados
FROM stage.contratos;
