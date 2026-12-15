# Projeto 01 — Inteligência sobre Contratos Públicos (Ceará)

Mentoria DataDT 360. Pipeline de extração e tratamento: API de contratos do Ceará Transparente + cadastro de unidades gestoras (Amazon S3) → PostgreSQL (raw e stage) → DW → Power BI.

Design: [docs/designs/pipeline_extracao_contratos.md](docs/designs/pipeline_extracao_contratos.md) · Decisões: [docs/decisions.md](docs/decisions.md) · Exploração da API: [docs/api_exploration.md](docs/api_exploration.md)

## 1. O que o pipeline faz

```text
API (6.364 páginas)  ─┐                       ┌─ raw.contratos (jsonb) ─┐
                      ├─ extract ─► raw/<id>/ ┤                         ├─ SQL ─► stage.* ─► (DW) ─► Power BI
S3 (unid. gestoras) ─┘   (arquivos .gz,       └─ raw.unidades_gestoras ─┘
                           nunca alterados)        load (1 transação)        validate ─► docs/evidence/<id>/
```

- **Python** só baixa os dados e registra o que aconteceu. **As regras ficam em SQL** (`sql/`), e o Analista de Dados é o dono delas.
- Cada carga completa lê a API inteira, em cerca de 2 h (a API fica mais lenta nas páginas finais). Rodar o `load` de novo não chama a API e leva cerca de 15 min.

## 2. Pré-requisitos

- Python 3.11+
- PostgreSQL 16+ ([instalador para Windows](https://www.postgresql.org/download/windows/)). Os SQLs usam `pg_input_is_valid`, que só existe a partir da versão 16.
- Git

## 3. Instalação

PowerShell (Windows):

```powershell
git clone https://github.com/mateusbomfim-ship-it/conecta-bi.git ; cd conecta-bi
python -m venv .venv
.venv\Scripts\Activate.ps1
pip install -r requirements.txt
Copy-Item .env.example .env
```

bash (Linux/macOS/Git Bash):

```bash
git clone https://github.com/mateusbomfim-ship-it/conecta-bi.git && cd conecta-bi
python -m venv .venv && source .venv/bin/activate   # Git Bash: source .venv/Scripts/activate
pip install -r requirements.txt
cp .env.example .env
```

Crie o banco uma vez, com o `psql` ou o pgAdmin: `CREATE DATABASE conecta_bi;` O pipeline cria sozinho as tabelas e os schemas:

| Schema | Tabelas | Conteúdo |
|---|---|---|
| `load` | `log`, `page` | Registro de cada carga e de cada página baixada |
| `raw` | `contratos`, `unidades_gestoras` | Dados exatamente como vieram, só da carga atual |
| `stage` | `contratos`, `contratos_hist`, `unidades_gestoras`, `rejeicoes` | Dados tipados e validados, para o Analista e o Power BI |

Banco criado antes de 06/12, com as tabelas no `public`: rode uma vez `sql/migracoes/2026-12-06_schemas.sql` (psql ou pgAdmin). Ele move as tabelas sem perder dados.

## 4. Configuração

Edite o `.env`. **Ele nunca vai para o git.**

| Chave | O que é |
|---|---|
| `PG_HOST`, `PG_PORT`, `PG_DB`, `PG_USER`, `PG_PASSWORD` | Conexão com o PostgreSQL |
| `API_BASE_URL` | Endpoint de contratos (já preenchido) |
| `REQUEST_DELAY_SECONDS` | Pausa entre páginas. Use 0, a menos que a API comece a bloquear |
| `UG_URL` | Link público do cadastro de unidades gestoras no S3 (já preenchido, não precisa de credencial) |
| `UG_LOCAL_PATH` | Alternativa: um arquivo local. **Se estiver preenchido, tem prioridade** |
| `S3_BUCKET`, `S3_KEY`, `AWS_REGION` | Só se o arquivo deixar de ser público: acesso ao S3 com credencial |
| `PG_DB_TEST` | Opcional: banco **separado** para o teste de integração, que apaga as tabelas desse banco |

### Credenciais da AWS

As chaves **não** vão no `.env`. Use o padrão da AWS:

```bash
pip install awscli   # ou o instalador oficial
aws configure        # grava em ~/.aws/credentials
```

Também funciona com as variáveis `AWS_ACCESS_KEY_ID` e `AWS_SECRET_ACCESS_KEY`, ou com `AWS_PROFILE`. Só é necessário se o arquivo deixar de ser público. Para usar o S3 com credencial, deixe `UG_URL` e `UG_LOCAL_PATH` vazios.

## 5. Verificar o ambiente

```bash
python -m pipeline check
```

Cada item aparece como `[OK]` ou `[FALHOU] motivo — como corrigir`. Rode este comando antes de qualquer carga.

## 6. Teste rápido (cerca de 1 minuto)

```bash
python -m pipeline run all --max-pages 3
```

Executa o fluxo inteiro com 3 páginas. A carga fica com o status `sample`, e a validação `01_completude` falha de propósito, porque a carga não está completa.

## 7. Carga completa

```bash
python -m pipeline run all
```

Faz o extract (cerca de 2 h; rode à noite), depois o load e o validate. O progresso aparece a cada 50 páginas. O log fica em `logs/<load_id>.log`.

Comandos separados:

| Comando | Faz | Chama a API? |
|---|---|---|
| `python -m pipeline extract [--max-pages N] [--resume ID]` | Baixa a API e o cadastro de UGs para `raw/<id>/` | sim |
| `python -m pipeline load [--load-id ID] [--from-snapshot PASTA]` | Carrega os arquivos no banco e roda `sql/20_stage` e `sql/30_dw` | não |
| `python -m pipeline validate [--load-id ID]` | Roda `sql/90_validation` e salva os CSVs | não |
| `python -m pipeline probe` | Testes exploratórios da API, gravados em `docs/api_exploration.md` | sim |

Sem `--load-id`, o `load` usa a pasta mais recente de `raw/`.

## 8. Retomada após falha

Se a extração parar por causa da rede ou de um Ctrl+C:

```bash
python -m pipeline extract --resume <load_id>
python -m pipeline load --load-id <load_id>
python -m pipeline validate --load-id <load_id>
```

As páginas já gravadas são puladas. Uma página só ganha o nome final depois de validada, então nunca sobra arquivo pela metade.

## 9. Rodar sem baixar a API (snapshot)

Peça ao engenheiro a pasta `raw/<load_id>/`, que é compartilhada **fora do git**. Depois rode:

```bash
python -m pipeline load --from-snapshot caminho/para/<load_id>
python -m pipeline validate
```

Todos os integrantes obtêm as mesmas contagens e os mesmos totais.

## 10. Evidências

`docs/evidence/<load_id>/summary.md` lista cada validação como passou, **FALHOU** ou informativa. Os CSVs trazem o resultado de cada consulta.

| Validação | Prova |
|---|---|
| `01_completude` | Os ids distintos batem com o total informado pela API |
| `02_ids_duplicados` | Nenhum contrato está duplicado na stage |
| `03_soma_raw_vs_stage` | A contagem e a soma da raw batem com a stage |
| `04_join_ug` | Cruzar com as unidades gestoras não multiplica contratos nem valores |
| `05_sem_ug` | Contratos cuja UG não está no cadastro |
| `06_ug_duplicadas` | Versões por ano de cada UG e códigos repetidos no mesmo ano |
| `07_rejeicoes` | Registros rejeitados e o motivo |
| `08_datas_vazias` | Datas `0001-01-01` convertidas em NULL |
| `09_reexecucao` | Uma reexecução registra `inserted=0` e `updated=0` |
| `10_hash_sem_updated_at` | Contratos que mudaram sem que o `updated_at` mudasse |

**Como provar a reexecução:** depois de uma carga completa, rode `python -m pipeline load --load-id <id>` e em seguida `validate`. A linha mais recente em `09_reexecucao.csv` tem que mostrar `inserted=0` e `updated=0`.

## 11. Conexão do Power BI

- Obter dados → **Banco de dados PostgreSQL**. Servidor `localhost:5432`, banco `conecta_bi`.
- Use **só as tabelas do schema `dw`** (`fato_contrato`, `dim_*`, `carga_atual`), e só de cargas com status `completed` em `load.log`.
- Relação ativa: `fato_contrato.sk_data_assinatura` → `dim_data.sk_data`. As outras 4 datas ficam inativas.
- No Power Query, **apague o passo automático "Tipo Alterado"** das colunas de código (`cod_gestora`, `cod_orgao` e outras). Elas são **Texto**. Se o Power BI converter para número, os zeros à esquerda somem.
- Valores monetários usam o tipo **Número decimal fixo**, não "Número decimal".
- Nunca some valores da `stage.contratos_hist`. Ela tem uma linha por versão de cada contrato.

## 11b. DW e notebook do Analista

- O DW (schema `dw`) é montado pelos scripts de `sql/30_dw/` dentro do próprio `load`. **As regras ficam em `sql/30_dw/000_parametros.sql`**: para mudar o período, as faixas de vencimento, as situações vigentes ou a chave do fornecedor, troque o valor ali e rode `python -m pipeline load`.
- As validações do DW são as de número 11 a 24 em `sql/90_validation/` e rodam no `validate`, como as demais.
- O notebook `notebooks/etapa2_dw_validacao.ipynb` (só leitura) confere os parâmetros pendentes com os dados, roda as validações e mostra a conciliação para o Power BI. Instale com `pip install -r requirements-notebook.txt` e abra com `jupyter lab`.
- Consultas de exploração avulsas: `sql/exploracao/` (não rodam no pipeline).

## 12. Glossário

- **Carga (load_id):** uma execução, identificada pelo horário UTC (`20261207T013000`). Cada origem (`api_contratos`, `s3_unidades_gestoras`, `stage`) ganha uma linha em `load.log`.
- **Nova tentativa:** automática, dentro de uma mesma página. São até 5 para erro HTTP e até 3 para conteúdo inválido.
- **Retomada:** continuar uma extração interrompida com o mesmo `load_id` (`--resume`).
- **Reexecução:** rodar o `load` de novo sobre os mesmos arquivos. Não pode duplicar nada.
- **Raw:** os dados exatamente como vieram. Ficam em arquivos `.json.gz` e nas tabelas `raw.*`.
- **Stage:** os dados tipados e validados em `stage.*`. O modelo é proposto ao Analista de Dados.
- **Status:** `completed` (carga completa), `partial` (faltaram páginas ou contratos), `sample` (rodou com `--max-pages`), `failed`.

## 13. Testes

```bash
pytest -q
```

Os testes unitários não precisam de banco. O teste de integração (`tests/test_load_sql.py`) só roda se `PG_DB_TEST` estiver preenchido. **Use um banco separado: o teste apaga as tabelas.**

## 14. Limitações conhecidas

- **A API não informa o que mudou desde a última carga.** Por isso toda atualização lê a base inteira, em cerca de 2 h. Existe um filtro por data de assinatura, mas não é usado: ele deixa de fora os contratos sem data. O período é aplicado no DW.
- **O histórico começa na primeira carga.** A API não guarda versões anteriores.
- **Um contrato só é atualizado na stage se o `updated_at` dele for mais novo.** Uma mudança de conteúdo sem `updated_at` novo não entra. A validação `10` mede quantas vezes isso acontece.
- **A API devolve erros com HTTP 200 e texto puro.** O pipeline valida o conteúdo de cada página.
- **O cadastro do S3 é de unidades gestoras (UG), com uma linha por UG por ano (2022 a 2026).** O cruzamento com os contratos é feito por `cod_gestora` (UG). Para cada UG, vale a versão do ano mais recente; as versões dos anos anteriores ficam só na raw. Isso afeta o nome histórico: um contrato de 2023 aparece com o nome atual da UG. O arquivo não traz o nome do órgão, só o código (`codigoorgao`).
- **UGs que não existem mais** (contratos antigos, de antes de 2022) ficam sem correspondência. A validação `05_sem_ug` conta quantos contratos estão nessa situação.
- **Não se sabe se `cpf_cnpj_financiador` é o documento do fornecedor.**

## 15. Contribuições

| Integrante | Papel | Entregas |
|---|---|---|
| mateusbomfim-ship-it | Engenheiro de Dados | Extração, raw, controle de carga, execução dos SQLs, evidências, README |
| _(preencher)_ | Analista de Dados | Aprovação da stage, modelo e scripts do DW (`sql/30_dw`), parâmetros, validações 11 a 24, dicionário, notebook |
| _(preencher)_ | Analista de BI | PBIX, catálogo de indicadores, conciliação com o DW |
