-- Cadastro de unidades gestoras: uma linha por código de UG.
-- O arquivo traz uma linha por UG por ano (2022-2026). Cruzar sem deduplicar multiplica contratos x5.
-- Regra (decisão do autor, a confirmar com o Analista): fica a versão do MAIOR ano; as demais são versões
-- antigas (contadas, não rejeitadas). Mesmo código repetido no MESMO ano é rejeitado (ug_duplicada).
-- Padronização: btrim; códigos já vêm com 6 dígitos e zeros à esquerda (lpad só se isso mudar).
TRUNCATE stage.unidades_gestoras;

CREATE TEMP TABLE _ug ON COMMIT DROP AS
SELECT linha, btrim(codigo) AS cod_gestora, btrim(titulo) AS titulo, btrim(sigla) AS sigla, btrim(cnpj) AS cnpj,
       btrim(codigoorgao) AS cod_orgao, tipoadministracao AS tipo_administracao, tipoug AS tipo_ug,
       btrim(gestao) AS gestao, nomepoder AS poder, nomemunicipio AS municipio,
       CASE WHEN ano ~ '^\d{4}$' THEN ano::int END AS ano,
       row_number() OVER (PARTITION BY btrim(codigo) ORDER BY ano DESC, linha DESC) AS n,
       count(*) OVER (PARTITION BY btrim(codigo), ano) AS no_mesmo_ano
FROM raw.unidades_gestoras;

INSERT INTO stage.unidades_gestoras
SELECT cod_gestora, titulo, sigla, cnpj, cod_orgao, tipo_administracao, tipo_ug, gestao, poder, municipio,
       ano, linha, current_setting('pipeline.load_id')
FROM _ug WHERE n = 1 AND cod_gestora <> '';

INSERT INTO stage.rejeicoes (load_id, origem, registro_id, campo, motivo, valor_bruto)
SELECT current_setting('pipeline.load_id'), 's3_unidades_gestoras', linha::text, 'codigo',
       CASE WHEN cod_gestora = '' THEN 'codigo_vazio' ELSE 'ug_duplicada' END, cod_gestora || ' / ' || coalesce(ano::text, '')
FROM _ug WHERE cod_gestora = '' OR (no_mesmo_ano > 1 AND n > 1);

INSERT INTO _load_counts VALUES
    ('ug_lidas',           (SELECT count(*) FROM raw.unidades_gestoras)),
    ('ug_unicas',          (SELECT count(*) FROM stage.unidades_gestoras)),
    ('ug_versoes_antigas', (SELECT count(*) FROM _ug WHERE n > 1 AND no_mesmo_ano = 1 AND cod_gestora <> '')),
    ('ug_duplicadas',      (SELECT count(*) FROM _ug WHERE n > 1 AND no_mesmo_ano > 1 AND cod_gestora <> ''));
