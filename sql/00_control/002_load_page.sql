-- Uma linha por página baixada da API. Registro do que aconteceu; quem decide a retomada são os arquivos raw.
CREATE TABLE IF NOT EXISTS load.page (
    load_id     text        NOT NULL,
    page        int         NOT NULL,
    status      text        NOT NULL CHECK (status IN ('ok','failed')),
    attempts    int,
    http_status int,
    records     int,
    bytes       bigint,
    duration_ms int,
    error       text,
    fetched_at  timestamptz,
    PRIMARY KEY (load_id, page)
);
