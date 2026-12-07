# Pipeline de Extração e Tratamento — Contratos Públicos do Ceará

*   **Author:** mateusbomfim-ship-it
*   **Status:** Proposed
*   **Date:** 2026-12-05

--------------------------------------------------------------------------------

## Overview

Este documento descreve a parte de Engenharia de Dados do Projeto 01 da Mentoria DataDT 360 ("Inteligência sobre Contratos Públicos"), na etapa de **extrair e tratar**. O prazo é 14/12/2026.

O pipeline é escrito em Python, roda com um comando e lê duas fontes:

- a API pública de contratos do Ceará Transparente;
- um arquivo de cadastro de órgãos guardado no Amazon S3.

Ele grava os dados brutos sem alterar nada e carrega uma stage no PostgreSQL. Cada carga fica registrada com identificador, origem, contagens e erros.

Este documento não cobre o DW e o Power BI, que vêm depois e dependem do que é feito aqui. A carga do DW entra no mesmo comando numa etapa seguinte (ver Non-Goals).

Divisão de responsabilidades no grupo:

| Papel | Responsabilidade nesta etapa |
|---|---|
| Engenheiro de Dados (autor) | Extração, camada raw, tabelas de controle de carga, execução dos scripts SQL, evidências de carga |
| Analista de Dados | Dono do modelo da stage e do DW. A stage descrita aqui é uma **proposta** que ele precisa aprovar ou alterar |
| Analista de BI | Consome o DW pelo Power BI. Nesta etapa, só precisa saber como conectar e quais regras de tipo seguir |

## The Problem

A equipe precisa de dados de contratos confiáveis para responder às perguntas de negócio do painel: valor total contratado, órgãos e fornecedores com maiores valores, evolução no tempo, vencimentos próximos e contratos sem órgão identificado. Hoje esses dados estão espalhados em duas fontes, e cada uma tem problemas que, se ignorados, produzem números errados sem que nenhum erro apareça.

**Problemas da API.** Verificados chamando a API em 05/12/2026:

- **O único filtro é a data de assinatura.** Ele usa `data_assinatura_inicio` e `data_assinatura_fim`, os dois juntos, no formato `DD/MM/AAAA`. Outros parâmetros, como `ano` e `per_page`, são ignorados. O filtro deixa de fora os contratos sem data de assinatura. Por isso a decisão do autor é ler sempre a base inteira: 6.364 páginas de 100 registros, 636.305 contratos, cerca de 1,6 GB, em uns 35 minutos medidos. O período é aplicado no DW.
- **Erros chegam como HTTP 200.** Se um parâmetro estiver errado, a API responde com status 200 e uma mensagem em `text/plain`, sem JSON. Por isso cada resposta precisa ter o corpo validado.
- **Não há histórico.** A API mostra só a situação atual de cada contrato. Os aditivos aparecem apenas somados.
- **Os valores vêm como texto e as datas vazias vêm como `0001-01-01T00:00:00.000-02:34`.** Converter de qualquer jeito gera centavos errados ou faz o processamento parar com erro.
- **A ordem das páginas não é documentada.** Em teste, ela ficou estável: lida duas vezes com 10 minutos de intervalo, veio idêntica. Mesmo assim, uma mudança durante a carga faria contratos serem pulados sem aviso. Por isso a verificação de completude continua no plano.

**Problemas do cadastro de órgãos no S3:**

- **Códigos com zeros à esquerda.** Eles somem se o arquivo for lido como número.
- **Códigos duplicados.** No cruzamento com os contratos, eles multiplicam os valores.
- **Acesso pendente.** As credenciais ainda não foram entregues.

**Exigências do enunciado:**

- reexecutar a carga sem duplicar contratos;
- registrar cada carga;
- tratar contratos sem órgão correspondente;
- não somar versões de um contrato como contratos diferentes;
- outro integrante deve conseguir executar tudo.

**Solução proposta, em uma frase:** extrair tudo uma vez para arquivos que nunca mudam, fazer o tratamento em SQL a partir desses arquivos, e provar com consultas salvas que as contagens e os totais batem.

## Goals

1.  **Extração completa e verificada.** Uma carga completa da API grava todas as páginas em `raw/<load_id>/`. Ao final, o número de `id`s distintos é comparado com o `total_records` informado pela API. Se faltar algum, a carga recebe o status `partial` e a diferença fica registrada.
2.  **Retomada sem recomeçar.** Uma carga interrompida continua a partir da primeira página que falta, com `--resume <load_id>`, sem baixar de novo as páginas que já estão gravadas.
3.  **Reexecução sem duplicar.** Rodar o `load` duas vezes sobre os mesmos arquivos deixa a stage igual: mesma contagem e mesma soma de `valor_contrato`, e a segunda execução registra `inserted=0, updated=0`. O resultado fica salvo em `docs/evidence/`.
4.  **Valores exatos.** Os valores monetários ficam em `NUMERIC` do início ao fim e nunca passam por `float`. A soma de `valor_contrato` na stage é igual à soma calculada a partir dos arquivos raw.
5.  **Órgãos sem distorção.** Os códigos de órgão ficam como texto em todas as camadas. As duplicatas do cadastro são registradas numa tabela de rejeições. O cruzamento entre contratos e órgãos não muda a contagem nem o valor total. A quantidade de contratos sem órgão correspondente é informada.
6.  **Toda carga é rastreável.** Cada carga gera uma linha em `load_log` com:
    - identificação: `load_id`, origem, início e fim;
    - resultado: status, contagens (lidos, inseridos, atualizados, rejeitados) e erros.

    Cada página gera uma linha em `load_page`.
7.  **Outro integrante consegue executar.** Um colega, seguindo só o README, executa `check` e `run all --max-pages 3` na máquina dele até 12/12.
8.  **Nenhum segredo no repositório.** As credenciais ficam só em `.env` ou `~/.aws/credentials`. O repositório tem apenas `.env.example`.

## Non-Goals

*   **Carga do DW.** As dimensões e fatos são modelados pelo Analista de Dados e ficam para a próxima etapa. Aqui fica preparado só o ponto de entrada: a pasta `sql/30_dw/`, executada pelo mesmo comando.
*   **Modelo final da stage.** O documento propõe colunas e tipos. A decisão é do Analista de Dados.
*   **Filtro por período na extração.** A API oferece um filtro por data de assinatura, mas ele perde os contratos sem essa data, e mudar o período exigiria extrair tudo de novo. Decisão do autor: carga completa, com o período aplicado no DW.
*   **Orquestradores e infraestrutura:** Airflow, Prefect, Docker obrigatório, Spark ou execução na nuvem.
*   **Requisições em paralelo.** A extração é sequencial, com novas tentativas e espera crescente entre elas. Paralelismo só será considerado se o teste de tempo mostrar que uma carga não cabe numa noite.
*   **Framework de qualidade de dados.** As validações são consultas SQL salvas em `sql/90_validation/`.
*   **Histórico anterior à primeira carga.** Ele não existe na fonte e não pode ser recuperado.
*   **Indicadores de valor pago.** O campo `calculated_valor_pago` é extraído e guardado, mas validar o que ele significa é tarefa do Analista de Dados e do Analista de BI.

## Open Questions

*   **Respondidas em 05/12** (ver `docs/api_exploration.md`):
    - Cada página leva 0,33 s em média (0,42 s no pior caso entre as 50 medidas), então a carga completa leva uns 35 minutos.
    - Nenhum cabeçalho de limite de requisições, e nenhuma resposta 429 em 50 páginas.
    - A ordem das páginas foi estável em 10 minutos.
*   **Contratos sem data de assinatura.**
    - Quantos existem? Aparecem como NULL na stage depois da primeira carga.
    - Isso define o que o DW faz com eles ao filtrar por período.
*   **Unicidade do `id`.**
    - Foi vista só nos registros que examinamos.
    - Teste: contar os `id`s distintos depois da primeira carga completa.
*   **Arquivo do S3.**
    - Bucket, caminho, formato (CSV, Excel ou JSON), nome das colunas e largura dos códigos são desconhecidos.
    - Depende do mentor. Prazo: 09/12.
*   **Regra de histórico.**
    - Proposta: tabela atual mais tabela de histórico identificada pelo hash do conteúdo.
    - Precisa da aprovação do Analista de Dados.
*   **Significado de `cpf_cnpj_financiador`.**
    - Não se sabe se é o documento do fornecedor.
    - Isso afeta a pergunta sobre fornecedores e deve ser decidido pelo Analista de Dados.
*   **Período de análise e frequência de atualização.** Ainda não foram combinados com o mentor.

## Critical User Journeys (CUJs)

### CUJ 1: Primeira carga completa (Engenheiro)

*   **Given**: o PostgreSQL está instalado, o `.env` está preenchido e `python -m pipeline check` passou.
*   **When**: o engenheiro executa `python -m pipeline run all`.
*   **Then**:
    - todas as páginas são gravadas em `raw/<load_id>/`;
    - a stage é carregada;
    - `load_log` registra o status `completed`, com o número de `id`s distintos igual ao `total_records` (ou o status `partial`, com a diferença);
    - as consultas de validação são salvas em `docs/evidence/<load_id>/`.

### CUJ 2: Carga interrompida (Engenheiro)

*   **Given**: uma carga foi interrompida na página 4.000 por queda de rede.
*   **When**: o engenheiro executa `python -m pipeline extract --resume <load_id>`.
*   **Then**:
    - só as páginas que faltam são baixadas;
    - `load_page` não tem lacunas;
    - as contagens finais batem com as de uma carga sem interrupção.

### CUJ 3: Reexecução como evidência (Engenheiro e mentor)

*   **Given**: uma carga completa já foi processada.
*   **When**: `python -m pipeline load` é executado de novo sobre os mesmos arquivos.
*   **Then**:
    - a segunda execução registra `inserted=0, updated=0`;
    - a contagem e a soma de `valor_contrato` não mudam;
    - a consulta de `id` duplicado não retorna linhas.

### CUJ 4: Colega executa sem baixar tudo (Analista de Dados ou de BI)

*   **Given**: o colega clonou o repositório, instalou o PostgreSQL e recebeu, fora do repositório, uma pasta de carga já extraída.
*   **When**: ele executa `python -m pipeline check` e depois `python -m pipeline load --from-snapshot <pasta>`.
*   **Then**:
    - a stage dele fica com as mesmas contagens e totais da carga do engenheiro;
    - qualquer erro de configuração aparece com uma mensagem que diz o que corrigir.

### CUJ 5: Cadastro de órgãos com problemas (Engenheiro)

*   **Given**: o arquivo do S3 tem códigos duplicados, e alguns contratos têm `cod_orgao` que não existe no cadastro.
*   **When**: o pipeline carrega os órgãos e as validações rodam.
*   **Then**:
    - as duplicatas vão para a tabela de rejeições, com o motivo;
    - a contagem e o valor total dos contratos são iguais antes e depois do cruzamento;
    - os contratos sem órgão são contados e registrados.

## Technical Plan (Architecture)

### Visão geral do fluxo

```text
 API Ceará Transparente           Amazon S3 (ou arquivo local)
 6.364 páginas x 100              cadastro de órgãos
          │                                │
          ▼  extract (Python)              ▼  extract (Python)
 ┌──────────────────────────────────────────────────────────┐
 │ raw/<load_id>/page_00001.json.gz ... page_06364.json.gz  │  arquivos que
 │ raw/<load_id>/orgaos.<ext>  (cópia byte a byte)          │  nunca mudam
 └──────────────────────────────────────────────────────────┘
          │  load (Python: TRUNCATE + COPY, sem transformar)
          ▼
 ┌──────────────── PostgreSQL ──────────────────────────────┐
 │ raw_contratos (jsonb, só a carga atual)  raw_orgaos (texto)│
 │          │  sql/20_stage/*.sql  (regras em SQL)          │
 │          ▼                                               │
 │ stage_contratos (atual) · stage_contratos_hist (mudanças)│
 │ stage_orgaos (1 linha por código) · stage_rejeicoes      │
 │          │  sql/30_dw/*.sql  (próxima etapa, Analista)   │
 │          ▼                                               │
 │ DW ──────────────────────────────► Power BI (conector    │
 │                                     nativo PostgreSQL)   │
 │ load_log · load_page  (controle, em todas as etapas)     │
 └──────────────────────────────────────────────────────────┘
          │  validate (Python roda sql/90_validation/*.sql)
          ▼
 docs/evidence/<load_id>/*.csv
```

O princípio da arquitetura: **Python só move bytes e registra o que aconteceu. Toda regra de negócio fica em SQL.** Assim:
- o Analista de Dados pode ler e alterar as regras sem mexer em Python;
- corrigir uma regra exige só rodar `load` de novo, em minutos, sem chamar a API.

### Comandos

Um único ponto de entrada, `python -m pipeline <comando>`:

| Comando | O que faz | Chama a API? |
|---|---|---|
| `check` | Verifica a versão do Python, a conexão com o PostgreSQL, se a API responde, se o arquivo de órgãos pode ser lido e se o `.env` está completo. Cada falha mostra o que corrigir | Sim (1 página) |
| `extract [--max-pages N] [--resume <load_id>]` | Baixa as páginas e o arquivo de órgãos para `raw/<load_id>/` | Sim |
| `load [--load-id X] [--from-snapshot <pasta>]` | Carrega os arquivos de uma carga no banco e roda `sql/20_stage/` e `sql/30_dw/` | Não |
| `validate [--load-id X]` | Roda `sql/90_validation/` e salva os resultados em CSV | Não |
| `run all [--max-pages N]` | Roda `extract`, `load` e `validate` em sequência | Sim |

O `load_id` é o horário de início em UTC no formato `AAAAMMDDTHHMMSS`, por exemplo `20261207T013000`. Ele pode ser ordenado e é legível.

### Componente 1: extração da API

1. Abre uma `requests.Session` com `Retry` do urllib3:
   - 5 tentativas, com espera crescente;
   - repete nos status 429, 500, 502, 503 e 504;
   - respeita o cabeçalho `Retry-After`;
   - só para requisições GET;
   - timeout de 5 s para conectar e 60 s para ler;
   - User-Agent genérico.
2. Lê a página 1 e grava em `load_log` o `total_records` e o `total_pages` iniciais. O status da carga fica `running`.
3. Para cada página de 1 até `total_pages`:
   - **Pula a página** se o arquivo já existe e tem a contagem certa. É isso que faz a retomada funcionar.
   - **Busca e valida a página.** O JSON precisa ser lido sem erro, `sumary.current_page` precisa ser igual ao número pedido, e a página precisa ter 100 registros (exceto a última).
   - **Se a validação falhar**, tenta de novo até 3 vezes. Esse laço é separado do `Retry`, que não percebe uma resposta 200 com conteúdo errado.
   - **Grava em `page_NNNNN.json.gz.tmp` e renomeia** para o nome final. Um arquivo pela metade nunca fica com o nome final.
   - Registra a página em `load_page` com status, tentativas, código HTTP, número de registros, bytes e duração.
   - Uma página que esgotou as tentativas fica `failed`, e a extração continua. No fim, as páginas com falha são tentadas de novo uma vez.
4. Lê a página 1 de novo e grava o `total_records` final.
5. Mostra o progresso a cada 50 páginas, no formato `página 1234/6364, ~14 min restantes`.
6. Ao terminar, o status fica `extracted`. Se alguma página ainda tiver falha, fica `partial`.

**Retomada.** `--resume <load_id>` usa a mesma pasta e o mesmo `load_id`. A fonte da verdade sobre o que já foi baixado são os arquivos válidos. A tabela `load_page` fica como registro do que aconteceu.

### Componente 2: extração do cadastro de órgãos

- Se `ORGAOS_LOCAL_PATH` estiver no `.env`, copia esse arquivo. Isso permite trabalhar antes de as credenciais chegarem.
- Senão, usa `boto3.client("s3").get_object(Bucket, Key)`, com a forma padrão de credenciais da AWS: variáveis de ambiente, `AWS_PROFILE` ou `~/.aws/credentials`. Não usa `list_objects`, porque a permissão de listar o bucket pode não ter sido dada.
- Grava os bytes sem alterar nada em `raw/<load_id>/orgaos.<ext>`.
- Registra em `load_log` uma linha com origem `s3_orgaos`, o caminho, o `ETag`, o tamanho e o número de linhas.
- Erros de credencial (`NoCredentialsError`, `AccessDenied`, região errada) aparecem como mensagem em português que aponta para a seção certa do README.

### Componente 3: carga no banco (`load`)

Tudo roda numa **única transação**. Se qualquer passo falhar, o banco volta ao estado anterior, e a stage nunca fica pela metade.

1. `TRUNCATE raw_contratos, raw_orgaos`.
2. Para cada arquivo de página, carrega com `COPY` uma linha por contrato: `load_id`, `page`, `id`, `payload jsonb`. O valor de `id` é extraído só para indexar. O JSON é lido com `parse_float=Decimal` para nunca passar por float.
3. Lê o arquivo de órgãos com `pandas` usando `dtype=str` e `keep_default_na=False`, ou com o leitor de Excel equivalente, e carrega em `raw_orgaos` com todas as colunas como texto.
4. Executa os arquivos de `sql/20_stage/` em ordem alfabética, depois os de `sql/30_dw/` (vazia nesta etapa).
5. Calcula as contagens e grava em `load_log`:
   - registros lidos, `id`s distintos, duplicados entre páginas;
   - inseridos, atualizados, sem mudança, rejeitados;
   - datas vazias convertidas em NULL.

   Compara os `id`s distintos com o `total_records` final e define o status `completed` ou `partial`.

### Modelo de dados — tabelas do engenheiro (decididas)

| Tabela | Chave | Conteúdo |
|---|---|---|
| `load_log` | `load_id`, `source` | Início e fim, status (`running`, `extracted`, `completed`, `partial`, `failed`), `total_records` no início e no fim, páginas ok e com falha, contagens do `load`, versão do código (hash do git), último erro |
| `load_page` | `load_id`, `page` | Status, tentativas, código HTTP, registros, bytes, duração em ms, erro |
| `raw_contratos` | `id`, `page` | `load_id` e `payload jsonb`. **Guarda só a carga atual** (decisão do autor) |
| `raw_orgaos` | número da linha | Colunas do arquivo, todas como texto, e `load_id` |

### Modelo de dados — stage (proposta para o Analista de Dados)

**`stage_contratos`** — uma linha por contrato, com a versão mais recente. Chave `id`.
- **Colunas:**
  - `id`, `cod_orgao` (texto), `cod_gestora` (texto), `num_contrato`, `descricao_objeto`, `modalidade`, `tipo`, `situacao`, `categoria`;
  - `nome_credor`, `doc_credor` (`plain_cpf_cnpj_financiador`, com significado a confirmar);
  - `valor_contrato`, `valor_aditivo`, `valor_empenhado`, `valor_pago`, todos `NUMERIC(18,2)`;
  - `data_assinatura`, `data_inicio`, `data_termino`, `data_termino_original`, `data_publicacao_doe`, todas `DATE`;
  - `updated_at` (`TIMESTAMPTZ`), `row_hash`, `first_load_id`, `last_load_id`, `last_seen_load_id`.
- **Upsert:** `INSERT ... ON CONFLICT (id) DO UPDATE ... WHERE excluded.updated_at > stage_contratos.updated_at` (decisão do autor). Um contrato com o mesmo `updated_at` não é alterado, e por isso a reexecução registra `updated=0`. **Limitação:** se a fonte alterar o conteúdo sem mudar o `updated_at`, a mudança não entra na stage. A consulta `10_hash_sem_updated_at.sql` conta esses casos para tornar o risco visível.

**`row_hash`** — `md5` do `payload jsonb` sem os campos que mudam sem que o contrato mude: `data_auditoria`, `data_processamento` e `updated_at`. Ele **não** decide a atualização. Serve para duas coisas: identificar as versões na tabela de histórico e detectar mudanças de conteúdo sem `updated_at` novo.
- O `jsonb` grava as chaves numa ordem fixa, então o mesmo conteúdo gera sempre o mesmo hash.
- Precisa ser confirmado na segunda carga: se muitos contratos "mudarem" sem motivo, há outro campo que deve sair do hash.

**`stage_contratos_hist`** — chave `(id, row_hash)`.
- Recebe as mesmas colunas tipadas e o `load_id` em que a versão apareceu pela primeira vez.
- Só insere quando o par é novo, então uma reexecução insere 0 linhas.
- O DW nunca lê esta tabela para somar valores.

**`stage_orgaos`** — uma linha por código padronizado.
- Regra de padronização: tirar espaços das pontas. Completar com zeros à esquerda até 8 dígitos só se o arquivo trouxer códigos mais curtos, o que só será decidido depois de ver o arquivo.
- Duplicatas: fica a primeira ocorrência no arquivo, e as outras vão para `stage_rejeicoes`.

**`stage_rejeicoes`** — `load_id`, origem, `registro_id`, campo, motivo, valor bruto.
- Registros rejeitados: `id` nulo, valor que não converte para número, data inválida diferente da data vazia `0001-01-01`, e órgão duplicado.

**Regras de tipo, em SQL:**
- Texto que começa com `0001-01-01` vira NULL.
- Datas de negócio usam os 10 primeiros caracteres convertidos para `DATE`, sem conversão de fuso.
- Valores só são convertidos depois de passar pela expressão `^-?\d+(\.\d+)?$`. O que não passa é rejeitado, com o motivo.

### Exclusões na fonte

Um contrato que existia e sumiu da API só pode ser detectado numa carga **`completed`**:
- `last_seen_load_id` é atualizado para todos os `id`s presentes;
- quem ficou para trás aparece numa consulta de validação.

Uma carga `partial` nunca atualiza `last_seen_load_id`. Nada é apagado da stage.

### Validações (`sql/90_validation/`)

Cada arquivo é uma consulta. O resultado vira um CSV em `docs/evidence/<load_id>/`.

1. `id`s distintos na raw comparados com o `total_records`, com a diferença.
2. `id` duplicado na stage. Deve retornar 0 linhas.
3. Contagem e soma de `valor_contrato`: raw (via `jsonb`) contra stage, mais rejeitados.
4. Contagem e soma antes e depois do cruzamento com `stage_orgaos`. Devem ser iguais.
5. Contratos sem órgão no cadastro: quantidade e valor.
6. Códigos duplicados no cadastro.
7. Rejeições por motivo.
8. Datas vazias convertidas, por campo.
9. Resumo das duas últimas linhas de `load_log`, que serve de evidência da reexecução.
10. Contratos cujo conteúdo mudou sem que o `updated_at` mudasse. Mede o risco da regra de atualização.

### Configuração

- `.env`, lido com `python-dotenv`, com:
  - `PG_HOST`, `PG_PORT`, `PG_DB`, `PG_USER`, `PG_PASSWORD`;
  - `API_BASE_URL`, `REQUEST_DELAY_SECONDS` (padrão 0);
  - `S3_BUCKET`, `S3_KEY`, `AWS_REGION`;
  - `ORGAOS_LOCAL_PATH` (opcional).
- As credenciais da AWS **não** vão no `.env` do projeto. Ficam na forma padrão da AWS.
- `.gitignore` inclui `.env`, `raw/` e `*.dump`.

### Dependências

- Python 3.11 ou mais recente;
- `requests`, `psycopg[binary]` (versão 3), `boto3`, `pandas`, `openpyxl` (só se o arquivo for Excel), `python-dotenv`;
- PostgreSQL 16 pelo instalador do Windows.

Não há orquestrador nem framework de log. Os logs usam o `logging` padrão, escrevendo no console e em `logs/<load_id>.log` em UTF-8.

## Alternatives Considered

### Alternativa A: Stage com as 79 colunas tipadas em Python (pandas)

*   **Prós**:
    - Tudo fica num lugar só.
    - O engenheiro controla os tipos.
    - Não precisa de `jsonb`.
*   **Contras**:
    - O Python teria de adivinhar regras que o enunciado dá ao Analista de Dados.
    - Cada mudança de regra exigiria mudar o Python.
    - Sem os arquivos raw, cada correção exigiria baixar de novo as 6.364 páginas.
    - O pandas quebra com a data vazia `0001-01-01` (erro `OutOfBoundsDatetime`) e converte valores para float, o que pode gerar diferenças de centavos.
*   **Motivo da rejeição**: Rejeitada pelo autor. As regras ficam em SQL para que o Analista seja dono delas, e o JSON bruto fica guardado para que se possa reprocessar sem chamar a API.

### Alternativa B: Chave `(id, updated_at)` na própria stage

*   **Prós**:
    - Guarda o histórico sem precisar de uma tabela extra.
    - A reexecução não insere nada.
*   **Contras**:
    - A stage passa a ter várias linhas por contrato, e qualquer soma feita sem filtro conta as versões como contratos diferentes. O enunciado proíbe isso.
    - Ninguém verificou se o `updated_at` muda junto com o conteúdo do contrato.
*   **Motivo da rejeição**: Rejeitada pelo autor. A stage guarda só a versão atual (chave `id`). O histórico fica numa tabela separada, identificado pelo hash do conteúdo. A atualização da stage usa o `updated_at`, e uma consulta de validação mede quantas vezes o conteúdo muda sem que o `updated_at` mude.

### Alternativa C: Só sobrescrever, sem tabela de histórico

*   **Prós**:
    - É a solução mais simples.
    - O enunciado permite "atualizar" o contrato.
    - Também é possível trocar a tabela inteira de uma vez.
*   **Contras**:
    - Perde as mudanças entre cargas.
    - A pergunta do enunciado sobre como preservar o histórico ganha só a resposta "não preservamos".
*   **Motivo da rejeição**: Rejeitada pelo autor como plano principal. Fica como **plano B**, documentado, se faltar tempo. Basta apagar `sql/20_stage/` dos arquivos de histórico.

### Alternativa D: Guardar todas as cargas em `raw_contratos`

*   **Prós**:
    - Dá para consultar em SQL qualquer versão de qualquer carga.
*   **Contras**:
    - Ocupa cerca de 1,5 GB a mais por carga.
    - O backup compartilhado com os colegas (`pg_dump`) fica pesado.
    - A tabela de histórico já registra as mudanças.
*   **Motivo da rejeição**: Rejeitada pelo autor. A tabela guarda só a carga atual, e os arquivos `.json.gz` guardam as anteriores.

### Alternativa E: Python carrega direto na stage, sem raw no banco

*   **Prós**:
    - Ocupa menos disco.
    - A carga termina mais rápido.
*   **Contras**: Tem o mesmo problema da Alternativa A. A tipagem e as regras voltam para o Python.
*   **Motivo da rejeição**: Rejeitada pelo autor pelo mesmo motivo da Alternativa A.

### Alternativa F: Guardar o progresso da extração num arquivo JSON

*   **Prós**: É simples e não depende do banco.
*   **Contras**: Depois de uma queda, o arquivo de progresso e o banco podem discordar sobre o que foi baixado.
*   **Motivo da rejeição**: Rejeitada pelo autor. O que decide se uma página foi baixada são os próprios arquivos de página válidos. A tabela `load_page` fica só como registro.

### Alternativa G: DuckDB, com exportação para Parquet

*   **Prós**:
    - É um arquivo só e não precisa instalar nada.
    - Lê os arquivos `.json.gz` diretamente.
*   **Contras**:
    - O Power BI só lê DuckDB por um driver ODBC ou por arquivos Parquet exportados.
    - Só um processo pode gravar de cada vez, e o Power BI aberto pode bloquear a carga.
*   **Motivo da rejeição**: Rejeitada pelo autor. Preferiu o conector nativo do Power BI e o tipo NUMERIC do PostgreSQL, aceitando que cada colega precise instalar o PostgreSQL.

### Alternativa H: SQLite

*   **Prós**: Não precisa instalar nada.
*   **Contras**:
    - Não tem um tipo decimal exato.
    - Precisa de um driver ODBC de terceiros para o Power BI.
*   **Motivo da rejeição**: Rejeitada pelo autor por causa dos valores monetários e do acesso pelo Power BI.

### Alternativa I: PostgreSQL gratuito hospedado (Neon, Supabase)

*   **Prós**:
    - Ninguém precisa instalar nada.
    - Todos usam o mesmo banco.
*   **Contras**: O limite de cerca de 0,5 GB é menor que o volume (cerca de 1,5 GB só na raw).
*   **Motivo da rejeição**: Rejeitada pelo autor por causa do limite de armazenamento.

### Alternativa J: Orquestrador (Airflow, Prefect) e Docker

*   **Prós**:
    - Agendamento.
    - Interface de monitoramento.
    - Aparência de projeto profissional.
*   **Contras**:
    - Não cabe em 9 dias.
    - Exige WSL2 e muita memória no Windows Home.
    - Dificulta o critério "outro integrante consegue executar".
*   **Motivo da rejeição**: Rejeitada pelo autor. Um único comando de linha atende os critérios de avaliação.

### Alternativa K: Requisições em paralelo

*   **Prós**: A extração ficaria de 3 a 4 vezes mais rápida.
*   **Contras**:
    - Em teste, a carga sequencial leva uns 35 minutos, então o paralelismo não é necessário.
    - O limite de requisições da API não é documentado, e o paralelismo aumenta o risco de bloqueio.
    - O código fica mais complexo de retomar e de depurar.
*   **Motivo da rejeição**: Rejeitada pelo autor. Em teste, a carga sequencial leva uns 35 minutos.

--------------------------------------------------------------------------------

## Non-Functional Requirements

*   **Segurança**:
    - Nenhuma credencial fica no repositório.
    - `.env` e `~/.aws/credentials` são lidos em tempo de execução. O `.gitignore` bloqueia `.env`, `raw/`, `logs/` e `*.dump`.
    - O User-Agent das requisições à API é genérico e não leva nome nem e-mail.
    - O arquivo de órgãos não sai do controle da equipe: ele fica em `raw/` e não vai para o git.
*   **Desempenho (estimativa, a confirmar no teste do dia 1)**:
    - **Extração:** 0,33 s por página em média, medido em 05/12, ou seja, uns 35 minutos por carga completa.
    - **Disco:** cerca de 150 a 300 MB por carga em gzip. No PostgreSQL, cerca de 1,5 GB para a raw e de 0,5 a 1 GB para a stage.
    - **`load`:** 636 mil linhas com `COPY` levam alguns minutos.
*   **Recuperação**:
    - O `load` roda numa transação única. Se falhar, a stage fica como estava.
    - Para voltar a uma carga anterior: `python -m pipeline load --load-id <anterior>`.
    - Se faltar tempo para o histórico, o plano B (Alternativa C) remove `040_stage_contratos_hist.sql`.

### Future Improvements

*   **Carga do DW**: os SQLs do Analista em `sql/30_dw/`, rodando pelo mesmo `load`.
*   **Agendamento**: Agendador de Tarefas do Windows chamando `run all` na frequência combinada com o mentor.
*   **Requisições em paralelo**: de 2 a 4 ao mesmo tempo, se o teste de tempo justificar.
*   **Apagar arquivos raw antigos**: manter só as últimas N cargas.

--------------------------------------------------------------------------------

## Detailed Implementation Plan

### Convenções que valem para todos os arquivos

*   **Como o SQL recebe parâmetros.** O Python chama `set_config('pipeline.load_id', <id>, true)` e `set_config('pipeline.load_complete', 'true'|'false', true)` dentro da transação. Os arquivos SQL leem esses valores com `current_setting('pipeline.load_id')`. Os SQLs não usam nenhuma marcação de modelo, então o Analista consegue rodá-los no pgAdmin definindo os mesmos valores à mão.
*   **Como o SQL devolve contagens.** Os SQLs de stage gravam as contagens numa tabela temporária `_load_counts(metric text, value bigint)`. Ao final, o Python lê essa tabela e grava os valores em `load_log`.
*   **Ordem de execução.** Os arquivos de cada pasta rodam em ordem alfabética, por isso têm prefixo numérico.
*   **Tabelas recriáveis.** Toda criação de tabela usa `CREATE TABLE IF NOT EXISTS`, então pode ser executada de novo sem erro.
*   **Nome do cliente HTTP.** O arquivo se chama `http_client.py`. O nome `http.py` não pode ser usado porque esconderia o módulo `http` do próprio Python.

### Target Files to Create/Modify

#### 1. `README.md` (Create)

*   **Type / Scope**: Documentação.
*   **Proposed Changes**: Seções:
    1. o que o pipeline faz, com o diagrama;
    2. pré-requisitos (Python 3.11 ou mais recente, PostgreSQL 16);
    3. instalação, com comandos para PowerShell e bash;
    4. configuração do `.env` e das credenciais da AWS;
    5. `check`;
    6. teste rápido com `run all --max-pages 3`;
    7. carga completa;
    8. retomada;
    9. execução a partir de uma pasta já extraída (snapshot);
    10. evidências;
    11. como o Power BI se conecta (host, banco, códigos como Texto, valores como "Número decimal fixo", usar só cargas `completed`);
    12. glossário (carga, nova tentativa, retomada, reexecução, stage);
    13. limitações conhecidas;
    14. contribuições de cada integrante.
*   **Por quê**: atende o critério "outro integrante consegue executar" e o item de entrega "README".

#### 2. `requirements.txt` (Create)

*   **Type / Scope**: Dependências.
*   **Proposed Changes**: versões fixas de `requests`, `urllib3>=2`, `psycopg[binary]>=3.1`, `boto3`, `pandas`, `openpyxl`, `python-dotenv` e `pytest`.
*   **Por quê**: todos os colegas instalam exatamente as mesmas versões.

#### 3. `.env.example` (Create)

*   **Type / Scope**: Configuração de exemplo.
*   **Proposed Changes**: todas as chaves da seção Configuração, com valores fictícios, mais um comentário avisando que as credenciais da AWS ficam em `~/.aws/credentials`.
*   **Por quê**: o enunciado exige uma configuração de exemplo sem segredos.

#### 4. `.gitignore` (Create)

*   **Type / Scope**: Controle de versão.
*   **Proposed Changes**: `.env`, `raw/`, `logs/`, `*.dump`, `__pycache__/` e `.venv/`. A pasta `docs/evidence/` **é** versionada.
*   **Por quê**: mantém segredos e dados volumosos fora do git. As evidências fazem parte da entrega.

#### 5. `pipeline/__init__.py` (Create)

*   **Type / Scope**: Pacote Python.
*   **Proposed Changes**: arquivo vazio.

#### 6. `pipeline/__main__.py` (Create)

*   **Type / Scope**: Interface de linha de comando (argparse).
*   **Proposed Changes**:
    - Subcomandos `check`, `probe`, `extract`, `load`, `validate` e `run`, com as opções `--max-pages`, `--resume`, `--load-id` e `--from-snapshot`.
    - Configura o `logging` para escrever no console e em `logs/<load_id>.log`, em UTF-8.
    - Erros esperados (configuração, credencial, conexão) mostram uma mensagem curta e terminam com código 1, sem mostrar o erro técnico completo.
*   **Por quê**: um único ponto de entrada, como definido no Technical Plan.

#### 7. `pipeline/config.py` (Create)

*   **Type / Scope**: Leitura de configuração.
*   **Proposed Changes**:
    - `load_config() -> Config`, uma estrutura imutável (dataclass congelada) com os campos do `.env`.
    - Valida que as chaves obrigatórias existem e informa quais faltam.
    - `S3_*` e `ORGAOS_LOCAL_PATH` são alternativos: pelo menos um dos dois precisa estar preenchido.

#### 8. `pipeline/db.py` (Create)

*   **Type / Scope**: Acesso ao PostgreSQL.
*   **Proposed Changes**:
    - `connect(cfg)` usa psycopg 3.
    - `run_sql_folder(conn, folder)` executa cada arquivo `.sql` em ordem e registra o nome e a duração.
    - `set_params(conn, load_id, load_complete)` define os valores lidos pelos SQLs.
    - `read_counts(conn) -> dict` lê `_load_counts`.
    - Na primeira execução, `ensure_control_tables(conn)` roda `sql/00_control` e `sql/10_raw`.

#### 9. `pipeline/http_client.py` (Create)

*   **Type / Scope**: Cliente HTTP.
*   **Proposed Changes**:
    - `make_session() -> requests.Session`, com `HTTPAdapter(max_retries=Retry(...))` configurado como no Technical Plan, User-Agent genérico e timeout padrão de (5, 60) segundos.
    - `fetch_page(session, base_url, page) -> (dict, meta)`: devolve o JSON lido com `parse_float=Decimal` e os metadados da resposta (status, bytes, duração em ms).
    - `validate_page(body, page, total_pages) -> str | None`: devolve o motivo do problema ou `None`. Verifica:
      - se existem `sumary` e `data`;
      - se `current_page` é igual ao número pedido;
      - se a página tem 100 registros (exceto a última);
      - se todo registro tem `id`.

#### 10. `pipeline/load_log.py` (Create)

*   **Type / Scope**: Registro das cargas.
*   **Proposed Changes**:
    - `new_load_id()` gera o identificador a partir do horário UTC.
    - `start(conn, load_id, source, **fields)`, `update(conn, load_id, source, **fields)` e `finish(conn, load_id, source, status, **fields)` gravam em `load_log`.
    - `page(conn, load_id, page, **fields)` faz o upsert em `load_page`.
    - Cada gravação é confirmada na hora (autocommit), fora da transação do `load`, para que o registro sobreviva mesmo que o `load` falhe.
    - Grava a versão do código com `git rev-parse --short HEAD`, ou `unknown` se o git não estiver disponível.

#### 11. `pipeline/extract_api.py` (Create)

*   **Type / Scope**: Extração da API.
*   **Proposed Changes**: `extract_api(cfg, conn, load_id, max_pages=None) -> status`, implementando os passos 1 a 6 do Componente 1.
    - `page_path(load_id, n)` monta o caminho `raw/<load_id>/page_{n:05d}.json.gz`.
    - `is_page_done(path, expected)` abre o gzip e confere a contagem de registros.
    - A gravação é atômica: grava em `.tmp` e depois chama `os.replace`.
    - `--max-pages` limita a varredura às N primeiras páginas. Nesse caso, a verificação de completude compara com N×100, e não com `total_records`, e a carga fica marcada `sample` em `load_log`.
    - `REQUEST_DELAY_SECONDS` define uma pausa entre páginas.
    - O progresso aparece a cada 50 páginas, com a estimativa de tempo restante.

#### 12. `pipeline/extract_orgaos.py` (Create)

*   **Type / Scope**: Extração do cadastro de órgãos.
*   **Proposed Changes**: `extract_orgaos(cfg, conn, load_id)`.
    - Se `ORGAOS_LOCAL_PATH` estiver definido, usa `shutil.copyfile`. Senão, usa `boto3.client("s3", region_name=...).get_object(...)` e grava o conteúdo sem alterar.
    - Registra `source='s3_orgaos'` em `load_log`, com o caminho, o ETag (ou `local`) e o tamanho.
    - Converte `botocore.exceptions.NoCredentialsError` e `ClientError` (403 AccessDenied, 404 NoSuchKey) em mensagens em português que apontam para a seção do README.

#### 13. `pipeline/load.py` (Create)

*   **Type / Scope**: Carga no banco.
*   **Proposed Changes**: `load(cfg, conn, load_id | snapshot_dir)`. Tudo numa transação:
    1. `TRUNCATE raw_contratos, raw_orgaos`.
    2. Lê cada página e grava uma linha por contrato com `COPY raw_contratos (load_id, page, id, payload) FROM STDIN`. O payload é serializado de novo com `json.dumps(default=str)` para que os `Decimal` virem texto sem perder precisão.
    3. Lê o arquivo de órgãos conforme a extensão:
       - `.csv`: `pd.read_csv(dtype=str, keep_default_na=False, encoding_errors="strict")`, tentando `utf-8-sig` e depois `latin-1`;
       - `.xlsx`: `pd.read_excel(dtype=str)`;
       - `.json`: `pd.read_json(dtype=False)`, convertendo tudo para texto.

       Depois grava em `raw_orgaos` com `COPY`. A tabela é criada com as colunas do arquivo, todas como `text`, mais `linha` e `load_id`.
    4. Calcula `distinct_ids` e compara com o `total_records` final, gravado em `load_log`, para definir `load_complete`.
    5. Chama `set_params`, depois `run_sql_folder('sql/20_stage')` e `run_sql_folder('sql/30_dw')`.
    6. Lê as contagens com `read_counts` e confirma a transação.
    7. Chama `finish` com o status `completed`, `partial` ou `sample`.

    Com `--from-snapshot <pasta>`, faz o mesmo sem nenhuma chamada à rede. O `load_id` vem do nome da pasta.

#### 14. `pipeline/validate.py` (Create)

*   **Type / Scope**: Evidências.
*   **Proposed Changes**: `validate(cfg, conn, load_id)` executa cada arquivo de `sql/90_validation/` e grava o resultado em `docs/evidence/<load_id>/<nome>.csv` com o módulo `csv`. Também gera um `summary.md` com uma tabela "consulta / linhas / passou?". Para as consultas que esperam zero linhas, o critério é zero linhas.

#### 15. `pipeline/check.py` (Create)

*   **Type / Scope**: Verificação do ambiente.
*   **Proposed Changes**: `check(cfg) -> bool`. Verifica:
    - se a versão do Python é 3.11 ou mais recente;
    - se `load_config()` funciona;
    - se a conexão com o banco responde a `SELECT 1`;
    - se a API devolve a página 1 e se ela passa em `validate_page`;
    - se o arquivo de órgãos existe (local) ou se `head_object` funciona (S3);
    - se há permissão de gravação em `raw/` e `logs/`.

    Mostra `[OK]` ou `[FALHOU] motivo, como corrigir` para cada item.

#### 16. `pipeline/probe.py` (Create)

*   **Type / Scope**: Investigação da API (testes do dia 1).
*   **Proposed Changes**: `probe(cfg)`:
    1. Cronometra as páginas 1 a 50 e calcula a média, o percentil 95 e o tempo estimado da carga completa.
    2. Busca as páginas 1, `total_pages/2` e `total_pages`, espera `--wait` minutos (padrão 10) e busca de novo. Compara as listas de `id` para saber se a ordem se manteve.
    3. Testa os parâmetros `sort=id`, `order=asc` e `per_page=500` e informa se mudam a resposta.
    4. Salva o resultado em `docs/api_exploration.md`, acrescentando ao arquivo.
*   **Por quê**: responde às Open Questions com evidência guardada, que o enunciado pede na etapa de exploração.

#### 17. `sql/00_control/001_load_log.sql` e `002_load_page.sql` (Create)

*   **Type / Scope**: Criação das tabelas de controle.
*   **Proposed Changes**: as colunas de `load_log` e `load_page` descritas no Technical Plan. `status` é texto com `CHECK` limitando aos valores `running`, `extracted`, `completed`, `partial`, `sample` e `failed`.

#### 18. `sql/10_raw/001_raw_contratos.sql` (Create)

*   **Type / Scope**: Criação da tabela raw.
*   **Proposed Changes**: `raw_contratos(load_id text, page int, id bigint, payload jsonb)`, com índice em `id`, sem chave única. Duplicatas entre páginas são esperadas e contadas.
*   **Nota**: a tabela `raw_orgaos` é criada dinamicamente em `load.py` a partir das colunas do arquivo, por isso não há arquivo SQL para ela.

#### 19. `sql/20_stage/010_create_stage_tables.sql` (Create)

*   **Type / Scope**: Criação das tabelas da stage (proposta ao Analista).
*   **Proposed Changes**: `stage_contratos`, `stage_contratos_hist`, `stage_orgaos`, `stage_rejeicoes`, com as colunas e tipos do Technical Plan, e a criação de `_load_counts` como tabela temporária que é apagada ao fim da transação (`ON COMMIT DROP`).

#### 20. `sql/20_stage/020_stage_orgaos.sql` (Create)

*   **Type / Scope**: Regra dos órgãos.
*   **Proposed Changes**:
    - Padroniza o código com `btrim`. A complementação com zeros à esquerda (`lpad`) fica num `CASE` comentado até o formato do arquivo ser conhecido.
    - Numera as ocorrências de cada código com `row_number() OVER (PARTITION BY codigo ORDER BY linha)`.
    - A primeira ocorrência vai para `stage_orgaos`, que é esvaziada e preenchida de novo a cada carga. As demais vão para `stage_rejeicoes` com o motivo `orgao_duplicado`.
    - Grava as contagens `orgaos_lidos`, `orgaos_unicos` e `orgaos_duplicados`.
    - **Os nomes das colunas do arquivo serão ajustados quando o arquivo chegar. É o único ponto do plano que depende dessa informação.**

#### 21. `sql/20_stage/030_stage_contratos.sql` (Create)

*   **Type / Scope**: Tipagem, rejeições e upsert dos contratos.
*   **Proposed Changes**:
    1. CTE `dedup`: uma linha por `id` da raw, usando `DISTINCT ON (id) ORDER BY id, updated_at DESC, page DESC`. Se o mesmo contrato aparecer em duas páginas, vale a versão com o `updated_at` mais recente.
    2. CTE `typed`: extrai os campos do `payload`.
       - Datas que começam com `0001-01-01` viram NULL.
       - Datas de negócio usam `left(x,10)::date`.
       - Valores só são convertidos se passarem pela expressão regular `^-?\d+(\.\d+)?$`.
       - `row_hash = md5((payload - 'data_auditoria' - 'data_processamento' - 'updated_at')::text)`.
    3. Linhas que falham em alguma regra vão para `stage_rejeicoes`, uma linha por campo com problema.
    4. As demais entram com `INSERT ... ON CONFLICT (id) DO UPDATE ... WHERE excluded.updated_at > stage_contratos.updated_at RETURNING (xmax = 0) AS inserido`. Os resultados alimentam as contagens `inserted`, `updated`, `unchanged`, `rejected` e `sentinel_dates`.

#### 22. `sql/20_stage/040_stage_contratos_hist.sql` (Create)

*   **Type / Scope**: Histórico.
*   **Proposed Changes**: `INSERT INTO stage_contratos_hist SELECT ... FROM stage_contratos ON CONFLICT (id, row_hash) DO NOTHING`. Grava a contagem `hist_new`. **Plano B: apagar este arquivo.**

#### 23. `sql/20_stage/050_last_seen.sql` (Create)

*   **Type / Scope**: Detectar contratos que sumiram da fonte.
*   **Proposed Changes**: só quando `current_setting('pipeline.load_complete') = 'true'`, faz `UPDATE stage_contratos SET last_seen_load_id = <load_id>` para os `id`s presentes na raw.

#### 24. `sql/30_dw/README.md` (Create)

*   **Type / Scope**: Marcador da próxima etapa.
*   **Proposed Changes**: explica que os SQLs do DW, escritos pelo Analista de Dados, entram aqui com prefixo numérico e rodam automaticamente no `load`, e que o membro "órgão não encontrado" usa a chave `-1`.

#### 25. `sql/90_validation/01_completude.sql` … `10_hash_sem_updated_at.sql` (Create)

*   **Type / Scope**: Consultas de validação.
*   **Proposed Changes**: as 10 consultas listadas no Technical Plan, uma por arquivo, com um comentário no topo dizendo qual resultado se espera. `09_reexecucao.sql` compara as duas últimas cargas `completed` em `load_log`. `10_hash_sem_updated_at.sql` conta os `id`s cujo `row_hash` na raw é diferente do que está na stage com o mesmo `updated_at`.

#### 26. `docs/decisions.md` (Create)

*   **Type / Scope**: Registro de decisões.
*   **Proposed Changes**: uma linha por decisão, com data, decisão, responsável e motivo. Começa com as decisões deste documento: PostgreSQL, raw só com a carga atual, histórico por hash, primeira ocorrência para órgãos duplicados e sem paralelismo. As decisões pendentes ficam marcadas como `pendente`.

#### 27. `docs/data_dictionary.md` (Create)

*   **Type / Scope**: Dicionário de dados das tabelas do engenheiro e da stage proposta.
*   **Proposed Changes**: para cada coluna, o nome, o tipo, o campo de origem na API ou no S3 e a regra de transformação. O Analista de Dados assume este arquivo depois de aprovar a stage.

#### 28. `docs/api_exploration.md` (Create)

*   **Type / Scope**: Documentação da etapa 1 do enunciado (Exploração).
*   **Proposed Changes**: o endpoint, o formato da resposta, a lista dos cerca de 79 campos com exemplo, as limitações (o filtro de data só funciona pela data de assinatura, no formato `DD/MM/AAAA`, e responde com erro em HTTP 200; `sumary` vem escrito errado; datas vazias vêm como `0001-01-01`) e a saída do `probe`.

#### 29. `docs/evidence/.gitkeep` (Create)

*   **Type / Scope**: Pasta de evidências.
*   **Proposed Changes**: arquivo vazio, para a pasta existir no repositório antes da primeira carga.

#### 30. `tests/fixtures/page_ok.json`, `page_short.json`, `page_wrong_number.json`, `orgaos_sample.csv` (Create)

*   **Type / Scope**: Dados de teste.
*   **Proposed Changes**:
    - Páginas de exemplo com 3 registros reais copiados da API, incluindo uma data vazia `0001-01-01` e um valor com 4 casas decimais.
    - Um CSV de órgãos com o código `"08200003"`, uma duplicata e um código com espaço no fim.

#### 31. `tests/test_http_client.py` (Create)

*   **Type / Scope**: Teste unitário (pytest).
*   **Proposed Changes**:
    - `validate_page` aceita uma página válida e rejeita página curta que não é a última, `current_page` errado e registro sem `id`.
    - O JSON lido com `parse_float=Decimal` mantém `"1921.6"` como `Decimal`.

#### 32. `tests/test_extract_api.py` (Create)

*   **Type / Scope**: Teste unitário com a sessão HTTP falsa (`unittest.mock`).
*   **Proposed Changes**:
    - Uma página já gravada e válida é pulada.
    - Um `.tmp` deixado pela metade é ignorado e sobrescrito.
    - `--max-pages 2` grava só 2 arquivos.
    - Uma página que falha 3 vezes fica `failed` e a extração continua.

#### 33. `tests/test_load_sql.py` (Create)

*   **Type / Scope**: Teste de integração. Requer um PostgreSQL local e usa o banco `PG_DB_TEST`.
*   **Proposed Changes**: roda o `load` duas vezes sobre os dados de teste e confere:
    - a segunda carga tem `inserted=0` e `updated=0`;
    - a data vazia virou NULL;
    - `valor_contrato` é exato;
    - o código `"08200003"` manteve o zero;
    - a duplicata foi para `stage_rejeicoes`;
    - a contagem é igual antes e depois do cruzamento com órgãos.

    O teste é pulado (`pytest.skip`) se `PG_DB_TEST` não estiver definido.

### Verification Plan

*   **Instalação**: `pip install -r requirements.txt` num ambiente virtual novo, no Windows (PowerShell), sem erros.
*   **Testes**:
    - `pytest -q`: os testes unitários passam sempre.
    - `test_load_sql.py` passa com um PostgreSQL local.
*   **Ambiente**: `python -m pipeline check` mostra `[OK]` em todos os itens. Com o `.env` sem `PG_PASSWORD`, mostra a falha com a instrução de correção.
*   **Exploração**: `python -m pipeline probe` gera `docs/api_exploration.md` com o tempo estimado e o resultado da estabilidade da ordem das páginas.
*   **Teste rápido**: `python -m pipeline run all --max-pages 3` termina em menos de 2 minutos, com o status `sample` e as evidências geradas.
*   **Carga completa nº 1**: `run all` termina com o status `completed`, ou com `partial` e a diferença registrada. `01_completude.csv` mostra os `id`s distintos e o `total_records`.
*   **Reexecução**: `python -m pipeline load --load-id <nº1>` registra `inserted=0` e `updated=0`, e `09_reexecucao.csv` mostra a mesma contagem e a mesma soma.
*   **Retomada**: interromper a extração com Ctrl+C perto da página 500 e rodar `extract --resume <id>`. `load_page` não pode ter lacunas, e as contagens precisam bater com uma carga sem interrupção.
*   **Carga completa nº 2**, em outro dia: `10_hash_sem_updated_at.csv` mostra quantos contratos mudaram de conteúdo sem que o `updated_at` mudasse.
    - Se for 0 ou próximo de 0, a regra do `updated_at` está confirmada.
    - Se for muito, levar ao Analista de Dados a troca da regra pelo hash. Mudar a regra é editar uma linha de `030_stage_contratos.sql`.
*   **Colega**: um integrante segue só o README e executa `check` e `load --from-snapshot`, obtendo as mesmas contagens. Até 12/12.
*   **Segredos**: `git grep -i -E "aws_secret|password="` não pode encontrar nenhum valor real.

--------------------------------------------------------------------------------

*Drafted with EGM*

--------------------------------------------------------------------------------

## Adendo 05/12: cadastro do S3 e resultados dos testes

Este adendo prevalece sobre o texto acima onde houver conflito.

*   **O cadastro do S3 é de unidades gestoras (UG), não de órgãos.**
    - O arquivo é público e não precisa de credencial (`UG_URL`). O acesso via boto3 continua disponível como alternativa.
    - Ele traz uma linha por UG por ano, de 2022 a 2026, e não tem o nome do órgão.
    - Detalhes em `docs/api_exploration.md`.
*   **A ligação entre contrato e UG** usa `stage_contratos.cod_gestora` = `stage_unidades_gestoras.cod_gestora`.
    - Para cada UG, vale a versão do ano mais recente.
    - Num mesmo ano, um código repetido é rejeitado como `ug_duplicada`.
    - `stage_orgaos` foi substituída por `stage_unidades_gestoras`. As validações 04, 05 e 06 passaram a se chamar `04_join_ug`, `05_sem_ug` e `06_ug_duplicadas`.
*   **Nomes que mudaram:**
    - Configuração: `ORGAOS_LOCAL_PATH` agora é `UG_LOCAL_PATH`, e foi acrescentado `UG_URL`.
    - Módulo: `extract_orgaos.py` agora é `extract_ug.py`.
    - Origem registrada no `load_log`: `s3_orgaos` agora é `s3_unidades_gestoras`.
    - Contagens no `load_log`: passaram a ser `ug_lidas`, `ug_unicas`, `ug_versoes_antigas` e `ug_duplicadas`.
*   **Valores:** usam `numeric` sem escala, e não `NUMERIC(18,2)`, para não arredondar valores que tenham mais de 2 casas decimais.

## Adendo 05/12 (noite): tempo real da carga completa

A primeira carga completa levou **cerca de 2 h** na extração, não 35 min: o tempo por página cresce com o número da página (detalhes em `docs/api_exploration.md`). A decisão de ler a base inteira continua valendo para a atualização diária, desde que rode à noite. Se o tempo virar problema, a alternativa já testada é o filtro por data de assinatura para as cargas incrementais.

## Adendo 06/12: schemas

As tabelas saíram do `public` e foram para três schemas, sem o prefixo no nome: `load.log` e `load.page`; `raw.contratos` e `raw.unidades_gestoras`; `stage.contratos`, `stage.contratos_hist`, `stage.unidades_gestoras` e `stage.rejeicoes`. Os nomes antigos citados acima (`stage_contratos`, `load_log` etc.) correspondem a essas tabelas. Bancos antigos migram com `sql/migracoes/2026-12-06_schemas.sql`.
