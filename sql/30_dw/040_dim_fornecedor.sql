-- Dimensão fornecedor: uma linha por fornecedor.
-- A chave depende de dw.param('fornecedor_chave'):
--   'documento' -> doc_credor só com dígitos (CPF = 11, CNPJ = 14)   [regra adotada]
--   'nome'      -> nome_credor normalizado (sem acento, maiúsculo)    [regra alternativa]
-- Contrato sem chave -> membro -1 ("Fornecedor não informado").
-- Nome exibido: o nome mais frequente da chave (empate: ordem alfabética).

-- Chave de cada contrato; usada também pela fato (060), na mesma transação.
CREATE TEMP TABLE _forn_contrato ON COMMIT DROP AS
SELECT id,
       doc,
       nome,
       CASE dw.param('fornecedor_chave') WHEN 'documento' THEN doc ELSE dw.normaliza(nome) END AS chave
FROM (SELECT id,
             nullif(regexp_replace(coalesce(doc_credor, ''), '\D', '', 'g'), '') AS doc,
             nullif(btrim(nome_credor), '')                                     AS nome
      FROM stage.contratos) c;

CREATE TEMP TABLE _forn ON COMMIT DROP AS
WITH nome_top AS (
    SELECT DISTINCT ON (chave) chave, nome
    FROM (SELECT chave, nome, count(*) AS n FROM _forn_contrato
          WHERE chave IS NOT NULL AND nome IS NOT NULL GROUP BY chave, nome) x
    ORDER BY chave, n DESC, nome
), doc_top AS (
    SELECT DISTINCT ON (chave) chave, doc
    FROM (SELECT chave, doc, count(*) AS n FROM _forn_contrato
          WHERE chave IS NOT NULL AND doc IS NOT NULL GROUP BY chave, doc) x
    ORDER BY chave, n DESC, doc
)
SELECT k.chave,
       d.doc,
       CASE length(d.doc) WHEN 11 THEN 'PF' WHEN 14 THEN 'PJ' ELSE 'Indefinido' END AS tipo_pessoa,
       coalesce(n.nome, '(nome não informado)')                                   AS nome,
       k.qtd_nomes,
       k.qtd_documentos
FROM (SELECT chave, count(DISTINCT dw.normaliza(nome)) AS qtd_nomes, count(DISTINCT doc) AS qtd_documentos
      FROM _forn_contrato WHERE chave IS NOT NULL GROUP BY chave) k
LEFT JOIN nome_top n ON n.chave = k.chave
LEFT JOIN doc_top  d ON d.chave = k.chave;

INSERT INTO dw.dim_fornecedor AS t (chave_fornecedor, doc_fornecedor, tipo_pessoa, nome_fornecedor, qtd_nomes,
                                    qtd_documentos, load_id)
SELECT chave, doc, tipo_pessoa, nome, qtd_nomes, qtd_documentos, current_setting('pipeline.load_id')
FROM _forn
ON CONFLICT (chave_fornecedor) DO UPDATE SET
    doc_fornecedor = EXCLUDED.doc_fornecedor, tipo_pessoa = EXCLUDED.tipo_pessoa,
    nome_fornecedor = EXCLUDED.nome_fornecedor, qtd_nomes = EXCLUDED.qtd_nomes,
    qtd_documentos = EXCLUDED.qtd_documentos, load_id = EXCLUDED.load_id
WHERE (t.doc_fornecedor, t.tipo_pessoa, t.nome_fornecedor, t.qtd_nomes, t.qtd_documentos)
      IS DISTINCT FROM
      (EXCLUDED.doc_fornecedor, EXCLUDED.tipo_pessoa, EXCLUDED.nome_fornecedor, EXCLUDED.qtd_nomes, EXCLUDED.qtd_documentos);

-- Fornecedores que não aparecem mais (ou chaves da regra anterior, se o parâmetro mudou).
DELETE FROM dw.dim_fornecedor d
WHERE d.sk_fornecedor <> -1
  AND NOT EXISTS (SELECT 1 FROM _forn f WHERE f.chave = d.chave_fornecedor);
