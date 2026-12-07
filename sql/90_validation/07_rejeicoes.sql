-- Registros rejeitados nesta carga, por origem, campo e motivo.
SELECT origem, campo, motivo, count(*) AS registros, min(valor_bruto) AS exemplo
FROM stage.rejeicoes
WHERE load_id = current_setting('pipeline.load_id')
GROUP BY origem, campo, motivo
ORDER BY registros DESC;
