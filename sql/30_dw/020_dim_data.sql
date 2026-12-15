-- Calendário: um dia por linha, de calendario_inicio a calendario_fim (dw.parametros).
-- A mesma dimensão é usada nos 5 papéis de data da fato (assinatura, início, término,
-- término original, publicação no DOE). Membros especiais: -1 não informada, -2 fora do calendário.

DELETE FROM dw.dim_data
WHERE sk_data > 0
  AND data NOT BETWEEN dw.param('calendario_inicio')::date AND dw.param('calendario_fim')::date;

INSERT INTO dw.dim_data (sk_data, data, ano, trimestre, mes, nome_mes, ano_mes, dia, dia_semana, nome_dia_semana, descricao)
SELECT to_char(d, 'YYYYMMDD')::int,
       d,
       extract(year FROM d)::int,
       extract(quarter FROM d)::int,
       extract(month FROM d)::int,
       (ARRAY['janeiro','fevereiro','março','abril','maio','junho','julho','agosto','setembro',
              'outubro','novembro','dezembro'])[extract(month FROM d)::int],
       to_char(d, 'YYYY-MM'),
       extract(day FROM d)::int,
       extract(isodow FROM d)::int,
       (ARRAY['segunda','terça','quarta','quinta','sexta','sábado','domingo'])[extract(isodow FROM d)::int],
       to_char(d, 'DD/MM/YYYY')
FROM generate_series(dw.param('calendario_inicio')::date, dw.param('calendario_fim')::date, interval '1 day') g(d0),
     LATERAL (SELECT d0::date AS d) x
ON CONFLICT (sk_data) DO NOTHING;
