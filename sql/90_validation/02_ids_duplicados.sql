-- expect: 0 rows
-- Nenhum contrato pode aparecer duas vezes na stage.
SELECT id, count(*) FROM stage.contratos GROUP BY id HAVING count(*) > 1;
