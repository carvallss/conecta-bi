-- Dimensão de classificação ("junk dimension"): uma linha por combinação de
-- modalidade, tipo, situação e categoria que existe na stage.
-- vigente = situação está em dw.param('situacoes_vigentes'). Recalculado a cada carga,
-- então trocar o parâmetro e rodar o load de novo já corrige o painel.

CREATE TEMP TABLE _clas ON COMMIT DROP AS
SELECT DISTINCT
       coalesce(nullif(btrim(modalidade), ''), '(não informado)') AS modalidade,
       coalesce(nullif(btrim(tipo), ''),       '(não informado)') AS tipo,
       coalesce(nullif(btrim(situacao), ''),   '(não informado)') AS situacao,
       coalesce(nullif(btrim(categoria), ''),  '(não informado)') AS categoria
FROM stage.contratos;

INSERT INTO dw.dim_classificacao AS t (chave, modalidade, tipo, situacao, categoria, vigente, load_id)
SELECT concat_ws('|', modalidade, tipo, situacao, categoria),
       modalidade, tipo, situacao, categoria,
       dw.normaliza(situacao) = ANY (dw.param_lista('situacoes_vigentes')),
       current_setting('pipeline.load_id')
FROM _clas
ON CONFLICT (chave) DO UPDATE SET vigente = EXCLUDED.vigente, load_id = EXCLUDED.load_id
WHERE t.vigente IS DISTINCT FROM EXCLUDED.vigente;

DELETE FROM dw.dim_classificacao d
WHERE NOT EXISTS (SELECT 1 FROM _clas c WHERE concat_ws('|', c.modalidade, c.tipo, c.situacao, c.categoria) = d.chave);
