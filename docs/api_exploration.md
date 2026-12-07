# Exploração da API de contratos

## Probe executado em 2026-12-05 11:46 UTC

### 1. Totais e cabeçalhos
- total_records: **636305**, total_pages: **6364**, records_per_page: 100
- Cabeçalhos relevantes: `{'cache-control': 'max-age=0, private, must-revalidate', 'server': 'volt-adc', 'transfer-encoding': 'chunked'}`

### 2. Tempo de 50 páginas sequenciais
- Média: **0.33 s**, p95: 0.42 s, mín: 0.27 s, máx: 0.43 s
- Tamanho médio (bytes recebidos): 250 KB
- Status HTTP: {200: 50}
- **Estimativa da carga completa (6364 páginas): 0.6 h**
- Problemas de validação: nenhum
- `id`s distintos / lidos: 5000 / 5000
- `id` crescente dentro de cada página: False; decrescente: False
- `id` ordenado entre páginas (crescente/decrescente): False / False
- `updated_at` ordenado (crescente/decrescente): False / False
- Primeiros ids da página 1: [544934, 304382, 660262, 566304, 371917]

### 3. Parâmetros testados (comparados com a página 1 sem parâmetros)
| Parâmetros | HTTP | registros | total_records | 3 primeiros ids | Efeito? |
|---|---|---|---|---|---|
| `{'sort': 'id'}` | 200 | 100 | 636305 | [544934, 304382, 660262] | não |
| `{'order': 'asc'}` | 200 | 100 | 636305 | [544934, 304382, 660262] | não |
| `{'order': 'desc'}` | 200 | 100 | 636305 | [544934, 304382, 660262] | não |
| `{'sort': 'id', 'order': 'asc'}` | 200 | 100 | 636305 | [544934, 304382, 660262] | não |
| `{'per_page': 500}` | 200 | 100 | 636305 | [544934, 304382, 660262] | não |
| `{'page_size': 500}` | 200 | 100 | 636305 | [544934, 304382, 660262] | não |
| `{'limit': 500}` | 200 | 100 | 636305 | [544934, 304382, 660262] | não |
| `{'data_inicio': '2024-01-01'}` | 200 | 100 | 636305 | [544934, 304382, 660262] | não |
| `{'data_assinatura_inicio': '2024-01-01'}` | 200 | - | - | - | não-JSON: text/plain; charset=utf-8 `'data_assinatura_inicio e data_assinatura_fim precisam ser pr'` |
| `{'ano': 2024}` | 200 | 100 | 636305 | [544934, 304382, 660262] | não |
| `{'updated_at': '2026-12-01'}` | 200 | 100 | 636305 | [544934, 304382, 660262] | não |

### 4. Estabilidade da ordem (intervalo de 10.0 min)
- total_records antes/depois: 636305 / 636305
- Página 1: lista idêntica = **True**, ids diferentes = 0
- Página 3182: lista idêntica = **True**, ids diferentes = 0
- Página 6364: lista idêntica = **True**, ids diferentes = 0

### 5. Filtro por data de assinatura (teste manual, 2026-12-05)
- **Existe filtro:** `data_assinatura_inicio` e `data_assinatura_fim`, os dois obrigatórios juntos, no formato **`DD/MM/AAAA`**.
- Com o formato ISO (`2024-01-01`), ou com só um dos dois parâmetros, a API responde **HTTP 200 com texto puro (`text/plain`)**. A mensagem é: "data_assinatura_inicio e data_assinatura_fim precisam ser preenchidas...". **Isto não é um erro HTTP**, então quem chama a API precisa validar o corpo da resposta.
- `01/01/2024` a `31/12/2024`: **44.329 contratos em 444 páginas**. A página 1 tem assinaturas entre 02/01 e 17/01, o que indica ordenação por data de assinatura (não confirmado nas demais páginas).
- Tempo da página 1 com filtro: 1,32 s, contra cerca de 0,33 s sem filtro.
- **Risco:** contratos com `data_assinatura` vazia (data `0001-01-01`) ficam fora de qualquer recorte por período. É preciso comparar a soma dos recortes com o total sem filtro.

### Conclusões
1. **Carga completa sem filtro:** cerca de 35 min (0,33 s × 6.364 páginas). A preocupação com "horas de varredura" não se confirmou.
2. **A ordem é estável:** as páginas 1, 3182 e 6364 vieram idênticas com 10 min de intervalo. A paginação sem filtro não é ordenada por `id` nem por `updated_at`.
3. **Nenhum cabeçalho de limite de requisições.** As 50 páginas seguidas voltaram todas com HTTP 200.
4. `sort`, `order`, `per_page`, `page_size`, `limit`, `ano`, `data_inicio` e `updated_at` são ignorados.

## Cadastro do S3 — unidades gestoras (05/12)

- **Origem:** `https://mentoria-datasets.s3.amazonaws.com/unidade_gestora_202612050722.csv`. Link público, `text/csv`, UTF-8, 1 MB, 5.023 linhas.
- **Colunas:** `id, codigo, titulo, cnpj, codigoorgao, sigla, tipoadministracao, tipoug, gestao, created_at, updated_at, ano, codigopoder, nomepoder, codigouf, nomemunicipio`.
- **É um cadastro de unidades gestoras, não de órgãos.** Tem uma linha por UG por ano: 967 linhas em 2022, 992 em 2023, 1.008 em 2024, 1.022 em 2025 e 1.034 em 2026.
  - São 1.034 códigos de UG diferentes e 144 `codigoorgao` diferentes.
  - Nenhum par (`codigo`, `ano`) aparece duas vezes.
  - Entre um ano e outro, 276 UGs mudaram de `titulo` e 7 mudaram de `codigoorgao`.
- **Formato dos códigos:** `codigo` tem 6 dígitos e `codigoorgao` tem 8. Os dois vêm entre aspas, com zeros à esquerda.
- **Não existe coluna com o nome do órgão**, só o código.
- **Ligação com os contratos:** testada numa amostra de 4.000 contratos, das páginas 1 a 40.

  | Chave | Contratos encontrados |
  |---|---|
  | `cod_gestora` = `codigo` | cerca de 100% (só 1 de fora, a UG `250001`, de 2007) |
  | `cod_orgao` = `codigoorgao` | 69,6% |

  O `cod_orgao` do contrato costuma ser mais específico que o do cadastro. Exemplo: o contrato traz `24200204`, e a UG correspondente está ligada a `24200004`.
- **Risco:** cruzar pelo código sem deduplicar multiplica cada contrato por até 5 (um por ano). Decisão: usar a versão do ano mais recente de cada UG (`sql/20_stage/020_stage_unidades_gestoras.sql`).

## Primeira carga completa (05/12, load_id 20261205T204740)

- Extração: 17:47 → 19:49, **2 h 02 min** para 6.364 páginas, 0 falhas. A estimativa de 35 min (feita com páginas do início) não se confirmou.
- A API fica mais lenta quanto maior o número da página: ~0,7 s/página no início e ~1,4 s/página no fim. Provavelmente paginação por OFFSET no servidor.
- Load (raw → stage) levou ~13 min; validate ~2 min.
- 636.305 linhas, 636.305 ids distintos, igual ao total da API. Nenhum rejeitado. 72.567 datas sentinela viradas em NULL.
