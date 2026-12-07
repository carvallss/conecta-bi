-- PROPOSTA ao Analista de Dados: colunas e tipos podem mudar; a regra de carga fica em 030/040.
-- Requer PostgreSQL 16+ (pg_input_is_valid).

CREATE SCHEMA IF NOT EXISTS stage;
CREATE TABLE IF NOT EXISTS stage.contratos (
    id                    bigint PRIMARY KEY,
    cod_orgao             text,      -- texto: preserva zeros à esquerda
    cod_gestora           text,
    num_contrato          text,
    descricao_objeto      text,
    modalidade            text,
    tipo                  text,
    situacao              text,
    categoria             text,
    nome_credor           text,
    doc_credor            text,      -- plain_cpf_cnpj_financiador: significado a confirmar
    valor_contrato        numeric,   -- numeric sem escala: exato, sem arredondar
    valor_aditivo         numeric,
    valor_empenhado       numeric,
    valor_pago            numeric,
    data_assinatura       date,
    data_inicio           date,
    data_termino          date,
    data_termino_original date,
    data_publicacao_doe   date,
    updated_at            timestamptz,
    row_hash              text NOT NULL,
    first_load_id         text NOT NULL,
    last_load_id          text NOT NULL,
    last_seen_load_id     text
);

-- Uma linha por versão de conteúdo de cada contrato. Nunca somar valores a partir desta tabela.
CREATE TABLE IF NOT EXISTS stage.contratos_hist (LIKE stage.contratos);
ALTER TABLE stage.contratos_hist DROP COLUMN IF EXISTS last_seen_load_id;
DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'stage_contratos_hist_pkey') THEN
        ALTER TABLE stage.contratos_hist ADD CONSTRAINT stage_contratos_hist_pkey PRIMARY KEY (id, row_hash);
    END IF;
END $$;

-- Cadastro de unidades gestoras (S3): uma linha por UG, versão do ano mais recente do arquivo.
-- Liga com stage.contratos.cod_gestora.
CREATE TABLE IF NOT EXISTS stage.unidades_gestoras (
    cod_gestora        text PRIMARY KEY,   -- 6 dígitos, texto
    titulo             text,
    sigla              text,
    cnpj               text,
    cod_orgao          text,               -- 8 dígitos (codigoorgao do arquivo)
    tipo_administracao text,
    tipo_ug            text,
    gestao             text,
    poder              text,
    municipio          text,
    ano                int,                -- ano da versão usada
    linha              int,
    load_id            text NOT NULL
);

CREATE TABLE IF NOT EXISTS stage.rejeicoes (
    load_id     text NOT NULL,
    origem      text NOT NULL,
    registro_id text,
    campo       text,
    motivo      text NOT NULL,
    valor_bruto text
);
DELETE FROM stage.rejeicoes WHERE load_id = current_setting('pipeline.load_id');

CREATE TEMP TABLE _load_counts (metric text, value bigint) ON COMMIT DROP;

-- Conversões usadas em 030. Data vazia da API vem como '0001-01-01T00:00:00.000-02:34' -> NULL.
CREATE OR REPLACE FUNCTION pg_temp.to_d(v text) RETURNS date LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE WHEN v IS NULL OR v = '' OR v LIKE '0001-01-01%' THEN NULL ELSE left(v, 10)::date END $$;
CREATE OR REPLACE FUNCTION pg_temp.to_n(v text) RETURNS numeric LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE WHEN v IS NULL OR v = '' THEN NULL ELSE v::numeric END $$;
