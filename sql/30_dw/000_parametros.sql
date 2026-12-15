-- =====================================================================================
-- PARÂMETROS DO DW — o único arquivo que precisa ser editado para mudar as regras.
-- =====================================================================================
-- Como mudar uma regra:
--   1. Troque o texto da coluna "valor" na lista abaixo (e, se quiser, o "status").
--   2. Rode de novo:  python -m pipeline load   (não chama a API; ~15 min)
--   3. Rode:          python -m pipeline validate
-- Os scripts 010 a 070 leem estes valores com dw.param('chave'). Nada mais precisa mudar.
--
-- Listas usam ";" como separador. Textos são comparados sem acento, sem diferença de
-- maiúsculas/minúsculas e sem espaços sobrando (função dw.normaliza).
--
-- status = 'decidido'  -> regra aprovada no documento da Etapa 2 (12/12)
-- status = 'PENDENTE'  -> valor provisório; confirmar com a consulta indicada
-- =====================================================================================

CREATE SCHEMA IF NOT EXISTS dw;

CREATE TABLE IF NOT EXISTS dw.parametros (
    chave         text PRIMARY KEY,
    valor         text NOT NULL,
    status        text NOT NULL,
    descricao     text NOT NULL,
    atualizado_em timestamptz NOT NULL DEFAULT now()
);

INSERT INTO dw.parametros AS p (chave, valor, status, descricao) VALUES
-- ---------------------------------------------------------------- período e datas
    ('periodo_inicio',  '2022-01-01', 'decidido',
     'Primeira data de assinatura do período de análise (AAAA-MM-DD). Contratos antes disso ficam com no_periodo = false.'),
    ('periodo_fim',     '',           'decidido',
     'Última data de assinatura do período (AAAA-MM-DD). Vazio = data de referência da carga.'),
    ('calendario_inicio', '1990-01-01', 'decidido',
     'Primeiro dia da dw.dim_data. Datas anteriores apontam para o membro -2 ("Fora do calendário") e aparecem na validação 19.'),
    ('calendario_fim',    '2060-12-31', 'decidido',
     'Último dia da dw.dim_data. Datas posteriores apontam para o membro -2.'),
-- ---------------------------------------------------------------- vencimento
    ('vencimento_faixas_dias', '30;60;90', 'decidido',
     'Limites das faixas de vencimento, em dias a partir da data de referência, em ordem crescente. O último é a janela de "próximo do fim".'),
    ('situacoes_vigentes', 'EM EXECUÇÃO - NORMAL;VIGENTE;EM ALTERAÇÃO;AGUARDANDO PUBLICAÇÃO DO ADITIVO;AGUARDANDO EMISSÃO DE EMPENHO', 'decidido',
     'Valores de stage.contratos.situacao que contam como contrato vigente. Separe vários com ";". Consulta 7 (14/12): PARALISADO ficou de fora (execução suspensa).'),
-- ---------------------------------------------------------------- órgão
    ('orgao_tipos_adm_direta', 'DIRETA', 'decidido',
     'Valores de tipo_administracao que identificam a UG de administração direta; o título dela vira o nome do órgão. Comparação exata (INDIRETA não conta).'),
    ('orgao_nome_sem_adm_direta', 'menor_ug', 'decidido',
     'Nome do órgão que não tem UG de administração direta (autarquias, fundações, empresas): "menor_ug" = título da UG de menor código do órgão; "codigo" = "Órgão <código>".'),
-- ---------------------------------------------------------------- fornecedor
    ('fornecedor_chave', 'documento', 'decidido',
     'Como identificar o fornecedor: "documento" (doc_credor só com dígitos) ou "nome" (nome_credor normalizado). Use "nome" se o critério de aceite do documento falhar.'),
-- ---------------------------------------------------------------- indicadores liberados para o BI
    ('liberar_valor_pago', 'sim', 'decidido',
     '"sim" quando valor_pago passar no critério (pago <= empenhado <= contrato + aditivo). Validação 20 (14/12): 99,1% coerentes. Exibir como "valor pago informado pela API".'),
    ('liberar_valor_atualizado', 'nao', 'PENDENTE: confirmar com a consulta 4 e amostra de aditivos',
     '"sim" quando ficar confirmado que valor_contrato não inclui os aditivos. Só sinaliza ao BI.')
ON CONFLICT (chave) DO UPDATE
   SET valor = EXCLUDED.valor, status = EXCLUDED.status, descricao = EXCLUDED.descricao, atualizado_em = now()
 WHERE (p.valor, p.status, p.descricao) IS DISTINCT FROM (EXCLUDED.valor, EXCLUDED.status, EXCLUDED.descricao);

-- =====================================================================================
-- Daqui para baixo não é preciso editar: funções de apoio e conferência dos valores.
-- =====================================================================================

-- Texto sem acento, maiúsculo, sem espaços repetidos. Usado em comparações e nomes.
CREATE OR REPLACE FUNCTION dw.normaliza(v text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
    SELECT nullif(regexp_replace(upper(translate(btrim(v),
        'áàâãäéèêëíìîïóòôõöúùûüçñÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑ',
        'aaaaaeeeeiiiiooooouuuucnAAAAAEEEEIIIIOOOOOUUUUCN')), '\s+', ' ', 'g'), '') $$;

-- Valor de um parâmetro. Erro claro se a chave não existir.
CREATE OR REPLACE FUNCTION dw.param(p_chave text) RETURNS text LANGUAGE plpgsql STABLE AS $$
DECLARE v text;
BEGIN
    SELECT valor INTO v FROM dw.parametros WHERE chave = p_chave;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Parâmetro "%" não existe em dw.parametros (sql/30_dw/000_parametros.sql)', p_chave;
    END IF;
    RETURN btrim(v);
END $$;

-- Parâmetro de lista ("A;B;C") já normalizado.
CREATE OR REPLACE FUNCTION dw.param_lista(p_chave text) RETURNS text[] LANGUAGE sql STABLE AS $$
    SELECT coalesce(array_agg(dw.normaliza(x)) FILTER (WHERE dw.normaliza(x) IS NOT NULL), '{}')
    FROM unnest(string_to_array(dw.param(p_chave), ';')) x $$;

-- Data de referência da carga: dia (horário de Fortaleza) em que a carga começou.
-- O load_id é o horário UTC no formato AAAAMMDDTHHMMSS.
CREATE OR REPLACE FUNCTION dw.data_referencia(p_load_id text) RETURNS date LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE WHEN p_load_id ~ '^\d{8}T\d{6}$'
                THEN ((to_timestamp(p_load_id, 'YYYYMMDD"T"HH24MISS')::timestamp AT TIME ZONE 'UTC')
                      AT TIME ZONE 'America/Fortaleza')::date
           END $$;

-- Conferência: valores inválidos param a carga com mensagem clara (nada é gravado).
DO $$
DECLARE f text[];
BEGIN
    IF NOT pg_input_is_valid(dw.param('periodo_inicio'), 'date') THEN
        RAISE EXCEPTION 'periodo_inicio inválido: "%". Use AAAA-MM-DD.', dw.param('periodo_inicio');
    END IF;
    IF dw.param('periodo_fim') <> '' AND NOT pg_input_is_valid(dw.param('periodo_fim'), 'date') THEN
        RAISE EXCEPTION 'periodo_fim inválido: "%". Use AAAA-MM-DD ou deixe vazio.', dw.param('periodo_fim');
    END IF;
    IF NOT (pg_input_is_valid(dw.param('calendario_inicio'), 'date') AND pg_input_is_valid(dw.param('calendario_fim'), 'date')) THEN
        RAISE EXCEPTION 'calendario_inicio/calendario_fim inválidos. Use AAAA-MM-DD.';
    END IF;
    IF dw.param('fornecedor_chave') NOT IN ('documento', 'nome') THEN
        RAISE EXCEPTION 'fornecedor_chave deve ser "documento" ou "nome", veio "%".', dw.param('fornecedor_chave');
    END IF;
    IF dw.param('orgao_nome_sem_adm_direta') NOT IN ('menor_ug', 'codigo') THEN
        RAISE EXCEPTION 'orgao_nome_sem_adm_direta deve ser "menor_ug" ou "codigo", veio "%".', dw.param('orgao_nome_sem_adm_direta');
    END IF;
    IF dw.param('liberar_valor_pago') NOT IN ('sim', 'nao') OR dw.param('liberar_valor_atualizado') NOT IN ('sim', 'nao') THEN
        RAISE EXCEPTION 'liberar_valor_pago e liberar_valor_atualizado aceitam só "sim" ou "nao".';
    END IF;
    f := dw.param_lista('vencimento_faixas_dias');
    IF cardinality(f) = 0 OR EXISTS (SELECT 1 FROM unnest(f) x WHERE x !~ '^\d+$') THEN
        RAISE EXCEPTION 'vencimento_faixas_dias deve ser uma lista de números separados por ";" (ex.: 30;60;90).';
    END IF;
    IF f::int[] <> (SELECT array_agg(x ORDER BY x) FROM unnest(f::int[]) x) THEN
        RAISE EXCEPTION 'vencimento_faixas_dias deve estar em ordem crescente.';
    END IF;
END $$;
