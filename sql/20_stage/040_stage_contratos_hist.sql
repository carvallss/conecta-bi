-- Histórico: uma linha por (id, row_hash). Reexecução insere 0 linhas.
-- Plano B (sem histórico): apagar este arquivo.
WITH ins AS (
    INSERT INTO stage.contratos_hist
    SELECT id, cod_orgao, cod_gestora, num_contrato, descricao_objeto, modalidade, tipo, situacao, categoria,
           nome_credor, doc_credor, valor_contrato, valor_aditivo, valor_empenhado, valor_pago,
           data_assinatura, data_inicio, data_termino, data_termino_original, data_publicacao_doe,
           updated_at, row_hash, first_load_id, last_load_id
    FROM stage.contratos
    ON CONFLICT (id, row_hash) DO NOTHING
    RETURNING 1
)
INSERT INTO _load_counts SELECT 'hist_new', count(*) FROM ins;
