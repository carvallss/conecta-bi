-- Reexecução do DW: a última execução do load para esta carga é comparada com a execução anterior
-- da MESMA carga e com os MESMOS parâmetros (000_parametros.sql e 005_orgao_nome_manual.sql).
-- Contagens, somas e assinatura da fato precisam ser idênticas.
-- Prova: rode `python -m pipeline load --load-id <id>` duas vezes e depois o validate.
-- Com só uma execução comparável, ok = true e a coluna "situacao" avisa que falta a segunda.
WITH h AS (
    SELECT * FROM dw.carga_hist WHERE load_id = current_setting('pipeline.load_id')
), ult AS (
    SELECT h.*, row_number() OVER (ORDER BY execucao DESC) AS n
    FROM h
    WHERE parametros_hash IS NOT DISTINCT FROM (SELECT parametros_hash FROM h ORDER BY execucao DESC LIMIT 1)
), a AS (SELECT * FROM ult WHERE n = 1), b AS (SELECT * FROM ult WHERE n = 2)
SELECT current_setting('pipeline.load_id') AS load_id,
       (SELECT count(*) FROM ult) AS execucoes,
       a.executado_em AS ultima, b.executado_em AS penultima,
       a.fato_linhas, b.fato_linhas AS fato_linhas_antes, a.soma_contrato, b.soma_contrato AS soma_contrato_antes,
       CASE WHEN a.execucao IS NULL THEN 'sem execução registrada para esta carga'
            WHEN b.execucao IS NULL THEN 'só 1 execução com estes parâmetros: rode o load de novo para gerar a prova'
            WHEN (a.fato_linhas, a.soma_contrato, a.soma_aditivo, a.soma_empenhado, a.soma_pago, a.assinatura_fato,
                  a.dim_ug_linhas, a.dim_fornecedor_linhas, a.dim_classificacao_linhas)
                 IS NOT DISTINCT FROM
                 (b.fato_linhas, b.soma_contrato, b.soma_aditivo, b.soma_empenhado, b.soma_pago, b.assinatura_fato,
                  b.dim_ug_linhas, b.dim_fornecedor_linhas, b.dim_classificacao_linhas)
                 THEN 'idênticas'
            ELSE 'DIFERENTES' END AS situacao,
       (a.execucao IS NOT NULL AND (b.execucao IS NULL OR
            (a.fato_linhas, a.soma_contrato, a.soma_aditivo, a.soma_empenhado, a.soma_pago, a.assinatura_fato,
             a.dim_ug_linhas, a.dim_fornecedor_linhas, a.dim_classificacao_linhas)
            IS NOT DISTINCT FROM
            (b.fato_linhas, b.soma_contrato, b.soma_aditivo, b.soma_empenhado, b.soma_pago, b.assinatura_fato,
             b.dim_ug_linhas, b.dim_fornecedor_linhas, b.dim_classificacao_linhas))) AS ok
FROM (SELECT 1) x LEFT JOIN a ON true LEFT JOIN b ON true;
