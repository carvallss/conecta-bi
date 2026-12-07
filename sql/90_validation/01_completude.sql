-- Completude: ids distintos lidos x total informado pela API (página 1 do arquivo raw).
-- ok = true quando a carga trouxe todos os contratos. Em carga 'sample' é esperado falso.
SELECT load_id, status, total_pages, pages_ok, total_records_end AS total_api, rows_read, distinct_ids, dup_ids,
       total_records_end - distinct_ids AS faltando,
       (distinct_ids >= total_records_end AND pages_ok = total_pages) AS ok
FROM load.log
WHERE load_id = current_setting('pipeline.load_id') AND source = 'stage';
