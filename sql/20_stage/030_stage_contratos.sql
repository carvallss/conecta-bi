-- Contratos: deduplica, valida tipos, rejeita o que não converte e faz o upsert na stage.
-- Regra de atualização (decisão do autor): só atualiza se o updated_at recebido for mais novo.
-- Limitação: mudança de conteúdo sem updated_at novo não entra (medida em 90_validation/10).

-- 1. Uma linha por id. updated_at comparado como texto ISO (mesmo fuso -03:00) para não falhar em cast.
CREATE TEMP TABLE _typed ON COMMIT DROP AS
SELECT DISTINCT ON (id)
       id, payload,
       md5((payload - 'data_auditoria' - 'data_processamento' - 'updated_at')::text) AS row_hash
FROM raw.contratos
ORDER BY id, payload->>'updated_at' DESC NULLS LAST, page DESC;

-- 2. Campos que precisam de conversão.
CREATE TEMP TABLE _fields ON COMMIT DROP AS
SELECT t.id, f.campo, f.tipo, t.payload->>f.campo AS valor
FROM _typed t
CROSS JOIN (VALUES
    ('valor_contrato', 'num'), ('calculated_valor_aditivo', 'num'),
    ('calculated_valor_empenhado', 'num'), ('calculated_valor_pago', 'num'),
    ('data_assinatura', 'date'), ('data_inicio', 'date'), ('data_termino', 'date'),
    ('data_termino_original', 'date'), ('data_publicacao_doe', 'date'), ('updated_at', 'ts')
) f(campo, tipo);

CREATE TEMP TABLE _rej ON COMMIT DROP AS
SELECT id, campo, valor,
       CASE tipo WHEN 'num' THEN 'valor_nao_numerico' ELSE 'data_invalida' END AS motivo
FROM _fields
WHERE valor IS NOT NULL AND valor <> '' AND valor NOT LIKE '0001-01-01%' AND (
       (tipo = 'num'  AND valor !~ '^-?\d+(\.\d+)?$')
    OR (tipo = 'date' AND NOT (valor ~ '^\d{4}-\d{2}-\d{2}' AND pg_input_is_valid(left(valor, 10), 'date')))
    OR (tipo = 'ts'   AND NOT pg_input_is_valid(valor, 'timestamptz')));

INSERT INTO stage.rejeicoes (load_id, origem, registro_id, campo, motivo, valor_bruto)
SELECT current_setting('pipeline.load_id'), 'api_contratos', id::text, campo, motivo, left(valor, 200) FROM _rej;

-- 3. Upsert dos válidos.
CREATE TEMP TABLE _up ON COMMIT DROP AS SELECT true AS inserido WHERE false;

WITH up AS (
    INSERT INTO stage.contratos AS s (
        id, cod_orgao, cod_gestora, num_contrato, descricao_objeto, modalidade, tipo, situacao, categoria,
        nome_credor, doc_credor, valor_contrato, valor_aditivo, valor_empenhado, valor_pago,
        data_assinatura, data_inicio, data_termino, data_termino_original, data_publicacao_doe,
        updated_at, row_hash, first_load_id, last_load_id)
    SELECT t.id,
           p->>'cod_orgao', p->>'cod_gestora', p->>'num_contrato', p->>'descricao_objeto',
           p->>'descricao_modalidade', p->>'descricao_tipo', p->>'descricao_situacao', p->>'categoria',
           p->>'descricao_nome_credor', p->>'plain_cpf_cnpj_financiador',
           pg_temp.to_n(p->>'valor_contrato'), pg_temp.to_n(p->>'calculated_valor_aditivo'),
           pg_temp.to_n(p->>'calculated_valor_empenhado'), pg_temp.to_n(p->>'calculated_valor_pago'),
           pg_temp.to_d(p->>'data_assinatura'), pg_temp.to_d(p->>'data_inicio'), pg_temp.to_d(p->>'data_termino'),
           pg_temp.to_d(p->>'data_termino_original'), pg_temp.to_d(p->>'data_publicacao_doe'),
           CASE WHEN p->>'updated_at' IS NULL OR p->>'updated_at' LIKE '0001-01-01%' THEN NULL
                ELSE (p->>'updated_at')::timestamptz END,
           t.row_hash, current_setting('pipeline.load_id'), current_setting('pipeline.load_id')
    FROM _typed t, LATERAL (SELECT t.payload AS p) x
    WHERE NOT EXISTS (SELECT 1 FROM _rej r WHERE r.id = t.id)
    ON CONFLICT (id) DO UPDATE SET
        cod_orgao = EXCLUDED.cod_orgao, cod_gestora = EXCLUDED.cod_gestora, num_contrato = EXCLUDED.num_contrato,
        descricao_objeto = EXCLUDED.descricao_objeto, modalidade = EXCLUDED.modalidade, tipo = EXCLUDED.tipo,
        situacao = EXCLUDED.situacao, categoria = EXCLUDED.categoria, nome_credor = EXCLUDED.nome_credor,
        doc_credor = EXCLUDED.doc_credor, valor_contrato = EXCLUDED.valor_contrato,
        valor_aditivo = EXCLUDED.valor_aditivo, valor_empenhado = EXCLUDED.valor_empenhado,
        valor_pago = EXCLUDED.valor_pago, data_assinatura = EXCLUDED.data_assinatura,
        data_inicio = EXCLUDED.data_inicio, data_termino = EXCLUDED.data_termino,
        data_termino_original = EXCLUDED.data_termino_original, data_publicacao_doe = EXCLUDED.data_publicacao_doe,
        updated_at = EXCLUDED.updated_at, row_hash = EXCLUDED.row_hash, last_load_id = EXCLUDED.last_load_id
    WHERE EXCLUDED.updated_at > s.updated_at OR (s.updated_at IS NULL AND EXCLUDED.updated_at IS NOT NULL)
    RETURNING (xmax = 0) AS inserido
)
INSERT INTO _up SELECT inserido FROM up;

INSERT INTO _load_counts VALUES
    ('inserted',       (SELECT count(*) FROM _up WHERE inserido)),
    ('updated',        (SELECT count(*) FROM _up WHERE NOT inserido)),
    ('rejected',       (SELECT count(DISTINCT id) FROM _rej)),
    ('unchanged',      (SELECT count(*) FROM _typed) - (SELECT count(DISTINCT id) FROM _rej) - (SELECT count(*) FROM _up)),
    ('sentinel_dates', (SELECT count(*) FROM _fields WHERE tipo IN ('date', 'ts') AND valor LIKE '0001-01-01%'));
