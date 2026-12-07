-- JSON de cada contrato exatamente como veio da API. Guarda só a carga atual (TRUNCATE a cada load);
-- as anteriores ficam em raw/<load_id>/*.json.gz. Sem chave única: um id repetido entre páginas é contado.
-- raw.unidades_gestoras é criada pelo load.py com as colunas do arquivo (todas text).
CREATE SCHEMA IF NOT EXISTS raw;
CREATE TABLE IF NOT EXISTS raw.contratos (
    load_id text   NOT NULL,
    page    int    NOT NULL,
    id      bigint NOT NULL,
    payload jsonb  NOT NULL
);
CREATE INDEX IF NOT EXISTS ix_raw_contratos_id ON raw.contratos (id);
