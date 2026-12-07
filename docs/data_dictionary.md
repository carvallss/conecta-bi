# Dicionário de dados (Engenharia + proposta de stage)

Depois de aprovar a stage, o Analista de Dados passa a ser o dono deste arquivo.

As tabelas ficam em três schemas: `load` (controle), `raw` (dados como vieram) e `stage` (dados tratados).

## Controle (schema `load`)

### load.log — uma linha por carga e por origem

Origens: `api_contratos`, `s3_unidades_gestoras`, `stage`.

| Coluna | Tipo | Significado |
|---|---|---|
| load_id | text | Horário UTC de início da carga (`AAAAMMDDTHHMMSS`) |
| source | text | Origem da linha |
| status | text | `running`, `extracted`, `completed`, `partial`, `sample` ou `failed` |
| started_at, finished_at | timestamptz | Início e fim |
| code_version | text | Commit do git que rodou a carga |
| source_path, source_etag, source_bytes | text, text, bigint | Arquivo ou URL de origem. O ETag vem do S3 (`local` quando o arquivo é local) |
| total_records_start, total_records_end | bigint | Total informado pela API no início e no fim |
| total_pages, pages_ok, pages_failed | int | Páginas esperadas, páginas gravadas e páginas com falha |
| rows_read, distinct_ids, dup_ids | bigint | Linhas lidas, ids distintos e ids repetidos entre páginas (stage) |
| inserted, updated, unchanged, rejected | bigint | Resultado do upsert na stage |
| sentinel_dates | bigint | Datas `0001-01-01` convertidas em NULL |
| hist_new | bigint | Novas versões gravadas em `stage.contratos_hist` |
| ug_lidas, ug_unicas, ug_versoes_antigas, ug_duplicadas | bigint | Resultado do cadastro de unidades gestoras: linhas lidas, UGs distintas, versões de anos anteriores e códigos repetidos no mesmo ano |
| last_error | text | Último erro |

### load.page — uma linha por página da API

| Coluna | Tipo | Significado |
|---|---|---|
| load_id, page | text, int | Chave |
| status | text | `ok` ou `failed` |
| attempts | int | Quantas tentativas foram feitas por conteúdo inválido |
| http_status, records, bytes, duration_ms | int | Detalhes da resposta |
| error | text | Motivo da falha |
| fetched_at | timestamptz | Quando foi gravada |

## Raw (schema `raw`)

| Tabela | Colunas | Observação |
|---|---|---|
| raw.contratos | load_id, page, id (bigint), payload (jsonb) | O JSON do contrato exatamente como a API devolveu. Guarda só a carga atual |
| raw.unidades_gestoras | linha, load_id e as colunas do arquivo (`codigo`, `titulo`, `cnpj`, `codigoorgao`, `sigla`, `tipoadministracao`, `tipoug`, `gestao`, `ano`, `nomepoder`, `nomemunicipio`, ...) | Todas as colunas são `text`. Os nomes viram minúsculas, sem acento, com `_` no lugar de espaços |

## Stage (schema `stage`, proposta)

### stage.contratos — uma linha por contrato, versão atual

| Coluna | Tipo | Origem na API | Regra |
|---|---|---|---|
| id | bigint (PK) | `id` | — |
| cod_orgao | text | `cod_orgao` | Texto, mantém os zeros à esquerda (8 dígitos) |
| cod_gestora | text | `cod_gestora` | — |
| num_contrato | text | `num_contrato` | Pode ser nulo |
| descricao_objeto | text | `descricao_objeto` | Pode conter quebras de linha |
| modalidade | text | `descricao_modalidade` | — |
| tipo | text | `descricao_tipo` | — |
| situacao | text | `descricao_situacao` | — |
| categoria | text | `categoria` | — |
| nome_credor | text | `descricao_nome_credor` | — |
| doc_credor | text | `plain_cpf_cnpj_financiador` | **Significado a confirmar** |
| valor_contrato | numeric | `valor_contrato` | Precisa ser numérico (`^-?\d+(\.\d+)?$`). Se não for, o contrato é rejeitado |
| valor_aditivo | numeric | `calculated_valor_aditivo` | Idem |
| valor_empenhado | numeric | `calculated_valor_empenhado` | Idem |
| valor_pago | numeric | `calculated_valor_pago` | Idem. Antes de usar num indicador, validar o que esse campo significa |
| data_assinatura | date | `data_assinatura` | Primeiros 10 caracteres, sem conversão de fuso. `0001-01-01` vira NULL |
| data_inicio | date | `data_inicio` | Idem |
| data_termino | date | `data_termino` | Idem. Fim da vigência, já considerando os aditivos |
| data_termino_original | date | `data_termino_original` | Idem |
| data_publicacao_doe | date | `data_publicacao_doe` | Idem |
| updated_at | timestamptz | `updated_at` | Decide se o contrato é atualizado |
| row_hash | text | payload | md5 do JSON, sem `data_auditoria`, `data_processamento` e `updated_at` |
| first_load_id, last_load_id | text | — | Carga em que o contrato entrou e carga da última atualização |
| last_seen_load_id | text | — | Última carga **completa** em que o contrato estava na API |

- **stage.contratos_hist:** mesmas colunas, sem `last_seen_load_id`. A chave é `(id, row_hash)`, com uma linha por versão. **Não use para somar valores.**
- **stage.unidades_gestoras:** uma linha por UG, com a versão do ano mais recente do arquivo. Colunas:
  - `cod_gestora` (PK, 6 dígitos, texto), ligada a `stage.contratos.cod_gestora`;
  - `titulo`, `sigla`, `cnpj`;
  - `cod_orgao` (`codigoorgao`, 8 dígitos);
  - `tipo_administracao`, `tipo_ug`, `gestao`, `poder`, `municipio`;
  - `ano` (ano da versão usada), `linha`, `load_id`.
- **stage.rejeicoes:** `load_id`, `origem`, `registro_id`, `campo`, `motivo` (`valor_nao_numerico`, `data_invalida`, `ug_duplicada` ou `codigo_vazio`), `valor_bruto`.
