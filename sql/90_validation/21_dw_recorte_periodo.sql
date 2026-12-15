-- Recorte do período: dentro do período + fora do período (com data) + sem data de assinatura = total.
-- Confere que nenhum contrato some nem é contado duas vezes ao aplicar o filtro de período.
WITH t AS (
    SELECT count(*) FILTER (WHERE no_periodo)                                  AS no_periodo,
           count(*) FILTER (WHERE NOT no_periodo AND sk_data_assinatura <> -1) AS fora_periodo,
           count(*) FILTER (WHERE sk_data_assinatura = -1)                     AS sem_data,
           count(*)                                                            AS total,
           sum(valor_contrato) FILTER (WHERE no_periodo)                       AS valor_no_periodo,
           sum(valor_contrato)                                                 AS valor_total
    FROM dw.fato_contrato
)
SELECT a.periodo_inicio, a.periodo_fim, t.*,
       (t.no_periodo + t.fora_periodo + t.sem_data = t.total
        AND t.no_periodo = (SELECT count(*) FROM stage.contratos
                            WHERE data_assinatura BETWEEN a.periodo_inicio AND a.periodo_fim)) AS ok
FROM t, dw.carga_atual a;
