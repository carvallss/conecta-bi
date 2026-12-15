-- DW x stage: a soma de cada valor precisa ser idêntica nas duas camadas (valores numeric exatos, sem arredondar).
WITH s AS (SELECT sum(valor_contrato) AS contrato, sum(valor_aditivo) AS aditivo,
                  sum(valor_empenhado) AS empenhado, sum(valor_pago) AS pago FROM stage.contratos),
     d AS (SELECT sum(valor_contrato) AS contrato, sum(valor_aditivo) AS aditivo,
                  sum(valor_empenhado) AS empenhado, sum(valor_pago) AS pago FROM dw.fato_contrato)
SELECT v.valor, v.stage, v.dw, v.stage IS NOT DISTINCT FROM v.dw AS ok
FROM s, d, LATERAL (VALUES ('valor_contrato', s.contrato, d.contrato), ('valor_aditivo', s.aditivo, d.aditivo),
                           ('valor_empenhado', s.empenhado, d.empenhado), ('valor_pago', s.pago, d.pago)) v(valor, stage, dw);
