# sql/30_dw — Data Warehouse (próxima etapa)

Os scripts do DW, escritos pelo Analista de Dados, entram nesta pasta com prefixo numérico
(`010_dim_orgao.sql`, `020_fato_contrato.sql`, ...) e rodam automaticamente no `python -m pipeline load`,
na mesma transação da stage, depois de `sql/20_stage/`.

Combinados:
- A fato lê só `stage.contratos` (versão atual). Nunca `stage.contratos_hist`.
- Órgão sem correspondência no cadastro vai para o membro `-1 / "Órgão não encontrado"`.
- O período de análise é aplicado aqui, não na extração.
- `current_setting('pipeline.load_id')` dá o id da carga em andamento.
