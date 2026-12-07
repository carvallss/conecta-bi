# Pipeline de Engenharia de Dados — Contratos Públicos do Ceará

* **Author:** mateusbomfim-ship-it
* **Date:** 2026-12-05

## Overview

Este documento descreve a parte de Engenharia de Dados do Projeto 01 da Mentoria DataDT 360 (Inteligência sobre Contratos Públicos). O prazo da etapa "extrair e tratar" é 14/12/2026.

O pipeline é escrito em Python, roda com um único comando, e qualquer integrante do grupo consegue executá-lo. Ele faz cinco coisas:

- extrai os 636.305 contratos da API pública do Ceará Transparente;
- extrai o cadastro de órgãos do Amazon S3;
- guarda os dados brutos sem nenhuma alteração;
- monta a stage em SQL, no PostgreSQL;
- registra cada carga: identificador, origem, contagens e erros.

O resultado atende os outros dois papéis do grupo:

- O **Analista de Dados** recebe os dados brutos completos e define a stage e o DW, mantendo o controle das regras.
- O **Analista de BI** recebe tabelas com tipos corretos, que o Power BI lê pelo conector nativo.

O que torna o trabalho diferente não é usar mais ferramentas, e sim apresentar provas:

- a reexecução não duplica contratos;
- cada carga é conferida contra o total informado pela API;
- contagens e totais batem entre stage, DW e Power BI.

### Fatos verificados na API (chamadas reais em 05/12/2026)

- **Endpoint:** `GET https://api-dados-abertos.cearatransparente.ce.gov.br/transparencia/contratos/contratos?page=N`. Não exige autenticação.
- **Volume:** a API devolve sempre 100 registros por página. São 6.364 páginas de cerca de 254 KB, o que dá aproximadamente 1,6 GB por varredura completa.
- **Filtros:** os parâmetros `ano` e `per_page` são ignorados e não existe filtro por data. Por isso, toda carga precisa ler todas as páginas.
- **Formato da resposta:** `{"sumary": {total_pages, current_page, total_records, records_per_page}, "data": [...]}`. A grafia "sumary" é da própria API.
- **Campos principais** (cada registro tem cerca de 79):
  - `id` (inteiro) e `updated_at`;
  - `cod_orgao`: texto de 8 dígitos com zeros à esquerda;
  - `descricao_nome_credor`;
  - `cpf_cnpj_financiador`: não está confirmado se é o documento do fornecedor;
  - valores em texto: `valor_contrato`, `calculated_valor_aditivo`, `calculated_valor_pago`, `calculated_valor_empenhado`;
  - datas em ISO com fuso -03:00.
- **Datas vazias** chegam com o valor fixo `0001-01-01T00:00:00.000-02:34`.
- **Aditivos** aparecem só como valores somados no próprio contrato. A API não guarda histórico de versões.
- **Ainda não verificado:** limite de requisições, tempo de resposta por página e se a ordem das páginas se mantém durante uma varredura.

## Analysis

### Conflitos principais e como resolvemos

1. **Cargas rápidas, mas a API obriga a ler tudo.**
   - O pipeline tem dois passos separados, `extract` e `load`.
   - O `extract` grava cada página como `raw/<load_id>/page_NNNNN.json.gz`. Esses arquivos nunca são alterados depois de gravados.
   - O `load` lê somente esses arquivos e nunca chama a API. Corrigir o tratamento ou reexecutar a carga leva segundos, não horas.
   - Os arquivos também marcam o progresso: uma página está concluída quando o arquivo existe e tem a quantidade certa de registros.

2. **Precisamos de histórico, mas a API só mostra a situação atual.** Cada varredura é tratada como uma foto completa da base.
   - A tabela atual da stage tem chave `id`. Ela só é atualizada quando o `updated_at` recebido é mais recente que o armazenado.
   - Uma tabela de histórico tem chave `(id, row_hash)`, onde `row_hash` é um resumo do conteúdo do contrato. Ela recebe uma nova linha somente quando o conteúdo muda.
   - O histórico começa na primeira carga. Isso é uma limitação e precisa estar documentado.
   - O DW lê só a versão atual, então versões nunca são somadas como contratos diferentes.

3. **Retomar uma carga interrompida, mas a ordem das páginas pode mudar.**
   - Contratos repetidos não causam problema, porque a deduplicação é feita por `id`.
   - Contratos pulados não geram nenhum erro. Por isso, cada carga termina comparando a quantidade de `id`s distintos com o `sumary.total_records`, lido no início e no fim.
   - Se faltar registro, a carga recebe status `partial`.
   - Uma carga `partial` nunca marca contratos como removidos.

4. **Os colegas precisam conseguir rodar, mas a varredura leva horas e as credenciais do S3 são pessoais.**
   - A opção `--max-pages 3` executa o fluxo completo em cerca de 1 minuto.
   - O comando `check` testa tudo antes da execução (versão do Python, banco, API e S3) e mostra uma mensagem clara para cada falha.
   - Um conjunto de arquivos já extraídos é compartilhado com a equipe, fora do repositório. Com ele, `load --from-snapshot` funciona sem chamar a API.

### Erros silenciosos

Os erros abaixo não geram mensagem de erro e só aparecem quando os totais não batem.

- **Dinheiro em ponto flutuante.** Somar 636 mil valores em float cria diferenças de centavos.
  - Converter com `Decimal` em Python e gravar como `NUMERIC(18,2)` no banco.
  - No Power BI, usar o tipo "Número decimal fixo".
- **A data vazia `0001-01-01...` quebra o pandas** com o erro `OutOfBoundsDatetime`. Converter para NULL e contar quantas vezes isso aconteceu em cada campo.
- **Zeros à esquerda somem** em três lugares: no pandas sem `dtype=str`, no Excel e no passo automático "Tipo Alterado" do Power BI. Os códigos ficam como texto em todas as camadas.
- **Códigos duplicados no cadastro do S3 multiplicam os valores no JOIN.**
  - O cadastro fica com uma linha por código, e as duplicatas vão para uma tabela de rejeições.
  - Uma verificação confirma que a quantidade de linhas e o valor total são iguais antes e depois do JOIN.
  - Contratos sem órgão correspondente recebem o membro "Órgão não encontrado".
- **Datas de negócio** (assinatura e vigência) usam os 10 primeiros caracteres, sem conversão para UTC.

### Resultado final ideal

- Um único comando, `python -m pipeline run all`.
- Cada execução reconstrói tudo a partir de arquivos que nunca são alterados.
- A segunda execução registra `inserted=0, updated=0`.
- Contagens e totais batem entre stage, DW e Power BI.

## Goals vs. Non-Goals

* **No escopo (até 14/12):**
  * extração completa da API, com novas tentativas automáticas e retomada após falha;
  * leitura do cadastro do S3, aceitando um arquivo local enquanto as credenciais não chegam;
  * camadas raw e stage no PostgreSQL, com tabela de rejeições;
  * tabelas `load_log` (uma linha por carga) e `load_page` (uma linha por página);
  * verificação de completude contra o `total_records` da API;
  * evidência de reexecução;
  * README com instruções para PowerShell e bash;
  * `.env.example` sem segredos.
* **Fora do escopo:**
  * Airflow, Prefect, Docker obrigatório, Spark e nuvem;
  * requisições em paralelo (fica só a nova tentativa com espera crescente);
  * framework próprio de qualidade de dados;
  * carga do DW nesta etapa. Ela entra depois como a pasta `sql/30_dw/`, executada pelo mesmo comando;
  * filtro por período na extração. Ele fica no DW.

## Alternatives Weighed

* **Stage com as 79 colunas tipadas em Python.** Rejeitada pelo autor: obriga a adivinhar as regras do Analista de Dados e a baixar tudo de novo a cada mudança. Com o raw em JSON e a tipagem em SQL, as regras ficam com o Analista.
* **Chave `(id, updated_at)` na própria stage.** Rejeitada pelo autor: a stage passaria a guardar várias versões do mesmo contrato, com risco de somá-las como contratos diferentes. O histórico fica numa tabela separada, identificado pelo resumo do conteúdo (hash).
* **Só sobrescrever, sem histórico.** É o plano B caso falte tempo. O enunciado permite "atualizar", desde que a escolha esteja documentada.
* **Arquivo JSON para guardar o progresso da carga.** Rejeitada pelo autor: depois de uma falha, o arquivo e o banco podem discordar. O que decide se uma página foi baixada são os arquivos raw válidos. A tabela `load_page` fica só como registro.
* **DuckDB com exportação para Parquet.** Rejeitada pelo autor: preferiu o conector nativo do Power BI e o tipo NUMERIC do PostgreSQL, mesmo que cada colega precise instalar o PostgreSQL.
* **SQLite.** Rejeitada pelo autor: não tem um tipo decimal exato e precisa de um driver ODBC de terceiros para o Power BI.
* **PostgreSQL gratuito hospedado (Neon, Supabase).** Rejeitada pelo autor: o limite de cerca de 0,5 GB é menor que o volume de dados.
* **Orquestrador (Airflow, Prefect).** Rejeitada pelo autor: não cabe em 9 dias e dificulta o critério "outro integrante consegue executar".

## Key Decisions & Staging for Next Steps

**Decisões tomadas**

* **Banco: PostgreSQL**, pelo instalador nativo do Windows.
  * O Power BI conecta com o conector nativo.
  * Valores em `NUMERIC`.
  * Atualização com `INSERT ... ON CONFLICT (id) DO UPDATE ... WHERE excluded.updated_at > t.updated_at`.
  * Carga em lote com `COPY` (psycopg 3).
  * Os colegas instalam o PostgreSQL ou restauram um backup gerado com `pg_dump`.
* **Biblioteca HTTP:** `requests` com o `Retry` do urllib3:
  * 5 tentativas, com espera crescente entre elas;
  * repete nos códigos 429 e 5xx, respeitando o cabeçalho `Retry-After`;
  * timeout de 5 s para conectar e 60 s para ler;
  * além disso, cada página é validada: o JSON precisa ser lido sem erro e ter 100 registros, exceto a última.
* **S3:** `boto3` com a forma padrão da AWS de encontrar credenciais (variáveis de ambiente ou `~/.aws/credentials`). O arquivo é lido com `dtype=str` e `keep_default_na=False`.
* **Arquitetura:**
  * raw imutável em gzip;
  * transformações em SQL, separadas nas pastas `00_control`, `10_raw`, `20_stage`, `30_dw` e `90_validation`;
  * um único ponto de entrada: `python -m pipeline check | extract | load | validate | run all`.

**Pendências**

* **Com o mentor:**
  * credenciais, bucket, caminho e formato do arquivo do S3, com prazo até 09/12. Se não chegarem, a entrega usa um arquivo local de exemplo e isso fica registrado como limitação;
  * período de análise;
  * frequência de atualização.
* **Com o Analista de Dados:** confirmar a regra de histórico (tabela atual mais histórico por hash) e a proposta de stage, que será enviada com a lista de campos.
* **Com o Analista de BI:** conexão com o PostgreSQL, uso apenas de cargas com status `completed`, códigos como Texto e valores como "Número decimal fixo".

**Testes do primeiro dia (antes do código principal)**

* Medir o tempo de 50 páginas para estimar a duração de uma varredura.
* Buscar as páginas 1, 3000 e 6364 duas vezes, com intervalo entre as buscas, e comparar os `id`s.
* Confirmar que o `id` é único depois da primeira varredura completa.
* Testar os parâmetros `sort`, `order` e `per_page`.

**Cronograma**

| Dia | Trabalho |
|---|---|
| 05/12 | Testes da API e mensagens ao mentor e aos analistas |
| 06/12 | Estrutura do projeto, cliente HTTP, `extract` gravando o raw, tabelas de log, opção `--max-pages` |
| 07/12 | Varredura completa nº 1, rodando de madrugada. Lista de campos enviada ao Analista |
| 08/12 | `load` do raw para a stage, rejeições, datas vazias e Decimal |
| 09/12 | Leitor do S3, stage de órgãos e verificação de duplicatas (prazo das credenciais) |
| 10/12 | Varredura nº 2 como evidência de reexecução, e consultas de reconciliação |
| 11/12 | Teste de retomada e de falhas simuladas |
| 12/12 | README e evidências. Um colega executa tudo seguindo só o README |
| 13–14/12 | Margem de segurança e congelamento do código |
