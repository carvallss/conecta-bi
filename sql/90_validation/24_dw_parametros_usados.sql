-- Informativa: parâmetros do DW usados nesta carga (sql/30_dw/000_parametros.sql). Os PENDENTES ainda precisam de confirmação.
SELECT chave, valor, status, atualizado_em
FROM dw.parametros
ORDER BY (status <> 'decidido') DESC, chave;
