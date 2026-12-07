-- Marca quem estava na fonte nesta carga. Só em carga completa: uma carga parcial
-- faria contratos parecerem removidos. Nada é apagado da stage.
UPDATE stage.contratos s
SET last_seen_load_id = current_setting('pipeline.load_id')
FROM (SELECT DISTINCT id FROM raw.contratos) r
WHERE s.id = r.id
  AND current_setting('pipeline.load_complete') = 'true'
  AND s.last_seen_load_id IS DISTINCT FROM current_setting('pipeline.load_id');
