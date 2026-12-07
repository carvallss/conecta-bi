-- Datas vazias (sentinela 0001-01-01) convertidas em NULL, por campo.
SELECT f.campo, count(*) AS vazias
FROM raw.contratos r
CROSS JOIN (VALUES ('data_assinatura'), ('data_inicio'), ('data_termino'), ('data_termino_original'),
                   ('data_publicacao_doe'), ('updated_at')) f(campo)
WHERE r.payload->>f.campo LIKE '0001-01-01%'
GROUP BY f.campo
ORDER BY vazias DESC;
