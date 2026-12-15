-- DW x stage: a fato precisa ter exatamente um registro por contrato da stage (nada perdido, nada duplicado).
SELECT (SELECT count(*) FROM stage.contratos)  AS contratos_stage,
       (SELECT count(*) FROM dw.fato_contrato) AS contratos_dw,
       (SELECT count(*) FROM stage.contratos) = (SELECT count(*) FROM dw.fato_contrato) AS ok;
