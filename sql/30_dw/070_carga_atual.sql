-- Registro da carga do DW.
-- dw.carga_atual: uma linha com a data de referência e o período usados (lida pelo Power BI).
-- dw.carga_hist:  uma linha por execução, com contagens, somas e uma "assinatura" da fato.
--                 Duas execuções do load sobre os mesmos arquivos precisam ter tudo igual (validação 22).

TRUNCATE dw.carga_atual;
INSERT INTO dw.carga_atual (load_id, carga_completa, data_referencia, periodo_inicio, periodo_fim, atualizado_em)
SELECT current_setting('pipeline.load_id'),
       current_setting('pipeline.load_complete') = 'true',
       data_referencia, periodo_inicio, periodo_fim, now()
FROM _cfg;                                                    -- criada em 060

INSERT INTO dw.carga_hist (load_id, executado_em, fato_linhas, soma_contrato, soma_aditivo, soma_empenhado, soma_pago,
                           assinatura_fato, dim_ug_linhas, dim_fornecedor_linhas, dim_classificacao_linhas, dim_data_linhas,
                           parametros_hash)
SELECT current_setting('pipeline.load_id'), now(),
       count(*), sum(valor_contrato), sum(valor_aditivo), sum(valor_empenhado), sum(valor_pago),
       sum(('x' || substr(md5(f::text), 1, 12))::bit(48)::bigint),
       (SELECT count(*) FROM dw.dim_ug), (SELECT count(*) FROM dw.dim_fornecedor),
       (SELECT count(*) FROM dw.dim_classificacao), (SELECT count(*) FROM dw.dim_data),
       (SELECT md5(string_agg(chave || '=' || valor, ';' ORDER BY chave))
          || md5(coalesce((SELECT string_agg(cod_orgao || '=' || nome_orgao, ';' ORDER BY cod_orgao) FROM dw.orgao_nome_manual), ''))
        FROM dw.parametros)
FROM dw.fato_contrato f;
