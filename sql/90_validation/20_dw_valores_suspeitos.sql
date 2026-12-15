-- Informativa: valores nulos, zerados ou negativos, e relações entre os valores (critério de aceite da consulta 4).
SELECT item, quantidade FROM (VALUES
    ('valor_contrato nulo',                     (SELECT count(*) FROM dw.fato_contrato WHERE valor_contrato IS NULL)),
    ('valor_contrato zero',                     (SELECT count(*) FROM dw.fato_contrato WHERE valor_contrato = 0)),
    ('algum valor negativo',                    (SELECT count(*) FROM dw.fato_contrato
                                                 WHERE least(valor_contrato, valor_aditivo, valor_empenhado, valor_pago) < 0)),
    ('pago maior que empenhado',                (SELECT count(*) FROM dw.fato_contrato WHERE valor_pago > valor_empenhado)),
    ('empenhado maior que contrato + aditivo',  (SELECT count(*) FROM dw.fato_contrato WHERE valor_empenhado > valor_atualizado)),
    ('pago maior que contrato + aditivo',       (SELECT count(*) FROM dw.fato_contrato WHERE valor_pago > valor_atualizado)),
    ('total de contratos',                      (SELECT count(*) FROM dw.fato_contrato))
) v(item, quantidade);
