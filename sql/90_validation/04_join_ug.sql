-- O cruzamento com o cadastro de unidades gestoras não pode multiplicar contratos nem valores.
WITH antes AS (
    SELECT count(*) AS n, sum(valor_contrato) AS soma FROM stage.contratos
), depois AS (
    SELECT count(*) AS n, sum(c.valor_contrato) AS soma
    FROM stage.contratos c LEFT JOIN stage.unidades_gestoras u ON u.cod_gestora = c.cod_gestora
)
SELECT antes.n AS contratos_antes, depois.n AS contratos_depois, antes.soma AS soma_antes, depois.soma AS soma_depois,
       (antes.n = depois.n AND antes.soma IS NOT DISTINCT FROM depois.soma) AS ok
FROM antes, depois;
