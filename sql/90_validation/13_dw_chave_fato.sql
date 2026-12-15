-- expect: 0 rows
-- Nenhum contrato pode aparecer duas vezes na fato (lista os repetidos, se houver).
SELECT id_contrato, count(*) AS vezes
FROM dw.fato_contrato
GROUP BY id_contrato
HAVING count(*) > 1;
