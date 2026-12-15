-- Informativa: datas vazias, fora do calendário ou incoerentes entre si.
SELECT item, quantidade FROM (VALUES
    ('assinatura vazia',                       (SELECT count(*) FROM dw.fato_contrato WHERE sk_data_assinatura = -1)),
    ('início vazio',                           (SELECT count(*) FROM dw.fato_contrato WHERE sk_data_inicio = -1)),
    ('término vazio',                          (SELECT count(*) FROM dw.fato_contrato WHERE sk_data_termino = -1)),
    ('publicação no DOE vazia',                (SELECT count(*) FROM dw.fato_contrato WHERE sk_data_publicacao = -1)),
    ('alguma data fora do calendário (-2)',    (SELECT count(*) FROM dw.fato_contrato
                                                WHERE -2 IN (sk_data_assinatura, sk_data_inicio, sk_data_termino,
                                                             sk_data_termino_original, sk_data_publicacao))),
    ('término antes do início',                (SELECT count(*) FROM stage.contratos WHERE data_termino < data_inicio)),
    ('término antes do término original',      (SELECT count(*) FROM stage.contratos WHERE data_termino < data_termino_original)),
    ('assinatura depois da data de referência',(SELECT count(*) FROM stage.contratos, dw.carga_atual a
                                                WHERE data_assinatura > a.data_referencia)),
    ('vigente com término já passado',         (SELECT count(*) FROM dw.fato_contrato WHERE faixa_vencimento = 'Já terminou'))
) v(item, quantidade);
