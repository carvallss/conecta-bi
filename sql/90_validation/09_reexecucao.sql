-- Evidência de reexecução: últimas cargas da stage. Ao rodar o load de novo sobre os mesmos
-- arquivos, a linha mais nova deve ter inserted = 0 e updated = 0. Total atual da stage ao final.
SELECT l.load_id, l.status, l.finished_at, l.rows_read, l.distinct_ids, l.inserted, l.updated, l.unchanged,
       l.rejected, l.hist_new,
       (SELECT count(*) FROM stage.contratos) AS stage_total_agora,
       (SELECT sum(valor_contrato) FROM stage.contratos) AS stage_soma_agora
FROM load.log l
WHERE l.source = 'stage' AND l.status <> 'failed'
ORDER BY l.finished_at DESC NULLS LAST
LIMIT 5;
