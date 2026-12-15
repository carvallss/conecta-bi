-- Informativa: os 20 maiores contratos por valor, para conferência visual (erros de digitação aparecem aqui).
SELECT f.id_contrato, f.num_contrato, u.nome_orgao, u.nome_ug, fo.nome_fornecedor, f.valor_contrato,
       d.descricao AS assinatura, left(f.descricao_objeto, 120) AS objeto
FROM dw.fato_contrato f
JOIN dw.dim_ug u          ON u.sk_ug = f.sk_ug
JOIN dw.dim_fornecedor fo ON fo.sk_fornecedor = f.sk_fornecedor
JOIN dw.dim_data d        ON d.sk_data = f.sk_data_assinatura
ORDER BY f.valor_contrato DESC NULLS LAST
LIMIT 20;
