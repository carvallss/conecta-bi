# Dicionário de dados

Dono: Analista de Dados (stage aprovada em 12/12/2026). A seção DW foi acrescentada na Etapa 2.

As tabelas ficam em quatro schemas: `load` (controle), `raw` (dados como vieram), `stage` (dados tratados) e `dw` (modelo para o Power BI).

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

## Stage (schema `stage`, aprovada em 12/12)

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

## DW (schema `dw`)

Esquema estrela. **O Power BI lê só este schema.** Regras em `sql/30_dw/000_parametros.sql`.

### dw.fato_contrato — uma linha por contrato (versão atual)

| Coluna | Tipo | Origem (stage.contratos) | Regra |
|---|---|---|---|
| id_contrato | bigint (PK) | `id` | Chave natural, igual à da API |
| num_contrato | text | `num_contrato` | Pode ser nulo |
| descricao_objeto | text | `descricao_objeto` | Pode ter quebras de linha |
| sk_ug | int (FK) | `cod_gestora` → `dim_ug.cod_gestora` | Sem correspondência → `-1` |
| sk_fornecedor | int (FK) | `doc_credor` ou `nome_credor` → `dim_fornecedor.chave_fornecedor` | Conforme `fornecedor_chave`. Vazio → `-1` |
| sk_classificacao | int (FK) | `modalidade` + `tipo` + `situacao` + `categoria` | Vazio vira "(não informado)" |
| sk_data_assinatura | int (FK) | `data_assinatura` | AAAAMMDD. NULL → `-1`; fora do calendário → `-2`. **Relação ativa no Power BI** |
| sk_data_inicio, sk_data_termino, sk_data_termino_original, sk_data_publicacao | int (FK) | datas correspondentes | Idem. Relações inativas (usar `USERELATIONSHIP`) |
| valor_contrato | numeric | `valor_contrato` | **Valor contratado** (medida principal) |
| valor_aditivo | numeric | `valor_aditivo` | — |
| valor_atualizado | numeric | `valor_contrato + coalesce(valor_aditivo, 0)` | Usar só com `liberar_valor_atualizado = sim` |
| valor_empenhado | numeric | `valor_empenhado` | — |
| valor_pago | numeric | `valor_pago` | Usar só com `liberar_valor_pago = sim`. Valor contratado ≠ valor pago |
| dias_para_termino | int | `data_termino − data_referencia` | Negativo = já terminou |
| faixa_vencimento | text | calculado | "Até 30 dias", "31 a 60 dias", "61 a 90 dias", "Mais de 90 dias", "Já terminou", "Sem data de término", "Não vigente" (limites em `vencimento_faixas_dias`) |
| faixa_vencimento_ordem | int | calculado | Ordem de exibição da faixa ("Classificar por coluna" no Power BI) |
| cod_orgao_contrato | text | `cod_orgao` | Só auditoria; o órgão oficial vem da UG |
| ug_encontrada | boolean | — | `false` quando `sk_ug = -1` |
| no_periodo | boolean | `data_assinatura` | Entre `periodo_inicio` e `periodo_fim` (vazio = data de referência). Sem data → `false` |
| presente_ultima_carga | boolean | `last_seen_load_id` | Contrato estava na última carga completa |
| load_id | text | — | Carga que gerou a linha |

### Dimensões

| Tabela | Uma linha por | Chave natural | Colunas | Membros especiais |
|---|---|---|---|---|
| dw.dim_ug | UG | `cod_gestora` (6 dígitos, texto) | `sk_ug`, `nome_ug`, `sigla_ug`, `cnpj_ug`, `cod_orgao` (8 dígitos), `nome_orgao`, `nome_orgao_regra` (`manual`, `ug_adm_direta`, `inferido`, `nao_encontrado`), `nome_orgao_inferido`, `tipo_administracao`, `tipo_ug`, `poder`, `municipio`, `ano_versao`, `load_id` | `-1` "Órgão não encontrado" |
| dw.dim_fornecedor | fornecedor | `chave_fornecedor` | `sk_fornecedor`, `doc_fornecedor` (só dígitos), `tipo_pessoa` (PF, PJ, Indefinido), `nome_fornecedor` (o mais frequente), `qtd_nomes`, `qtd_documentos`, `load_id` | `-1` "Fornecedor não informado" |
| dw.dim_classificacao | combinação | `chave` (modalidade\|tipo\|situacao\|categoria) | `sk_classificacao`, `modalidade`, `tipo`, `situacao`, `categoria`, `vigente` | — |
| dw.dim_data | dia | `data` | `sk_data` (AAAAMMDD), `ano`, `trimestre`, `mes`, `nome_mes`, `ano_mes`, `dia`, `dia_semana` (1 = segunda), `nome_dia_semana`, `descricao` | `-1` "Não informada", `-2` "Fora do calendário" |

### Controle e regras

| Tabela | Para que serve |
|---|---|
| dw.parametros | Regras de negócio (`chave`, `valor`, `status`, `descricao`). Editadas em `sql/30_dw/000_parametros.sql` |
| dw.orgao_nome_manual | Nome de órgão escrito à mão (`sql/30_dw/005_orgao_nome_manual.sql`) |
| dw.carga_atual | Uma linha: `load_id`, `carga_completa`, `data_referencia` (dia da carga em Fortaleza), `periodo_inicio`, `periodo_fim` |
| dw.carga_hist | Uma linha por execução do load: contagens, somas, assinatura da fato e hash dos parâmetros (validação 22) |

### Mapeamento origem → destino (resumo)

| Origem | Destino |
|---|---|
| `stage.contratos` (1 linha por contrato) | `dw.fato_contrato` (1 linha por contrato) |
| `stage.unidades_gestoras` + `dw.orgao_nome_manual` | `dw.dim_ug` |
| `stage.contratos.doc_credor` / `nome_credor` | `dw.dim_fornecedor` |
| `stage.contratos.modalidade`, `tipo`, `situacao`, `categoria` | `dw.dim_classificacao` |
| parâmetros `calendario_inicio` / `calendario_fim` | `dw.dim_data` |
| `stage.contratos_hist` | não vai para o DW (auditoria) |
