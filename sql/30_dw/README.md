# sql/30_dw — Data Warehouse

Scripts do DW, de responsabilidade do Analista de Dados. Rodam **sozinhos** no `python -m pipeline load`,
em ordem numérica, na mesma transação da stage (depois de `sql/20_stage/`). Se qualquer um falhar, nada é gravado.

## Onde mudar as regras

| Arquivo | O que editar |
|---|---|
| `000_parametros.sql` | **Todas as regras de negócio**: período de análise, faixas de vencimento, situações vigentes, tipo de administração que dá nome ao órgão, chave do fornecedor e liberação de `valor_pago` / `valor_atualizado`. Cada linha tem `status` (`decidido` ou `PENDENTE`) |
| `005_orgao_nome_manual.sql` | Nomes de órgão escritos à mão. Têm prioridade sobre a regra automática |

Depois de editar: `python -m pipeline load` (não chama a API) e `python -m pipeline validate`.
Valor inválido (data errada, opção inexistente) para a carga com uma mensagem dizendo o que corrigir.

## Scripts

| Script | Faz |
|---|---|
| `000_parametros.sql` | Grava `dw.parametros` e cria as funções `dw.param`, `dw.param_lista`, `dw.normaliza`, `dw.data_referencia` |
| `005_orgao_nome_manual.sql` | Grava `dw.orgao_nome_manual` |
| `010_schema_dw.sql` | Cria as tabelas (se não existirem), os membros especiais (-1, -2) e esvazia a fato |
| `020_dim_data.sql` | Calendário de `calendario_inicio` a `calendario_fim` |
| `030_dim_ug.sql` | UG + órgão (upsert por `cod_gestora`; nome do órgão: manual → UG de adm. direta → "Órgão <código>") |
| `040_dim_fornecedor.sql` | Fornecedor (upsert pela chave definida em `fornecedor_chave`) |
| `050_dim_classificacao.sql` | Modalidade + tipo + situação + categoria, com a flag `vigente` |
| `060_fato_contrato.sql` | Fato: 1 linha por contrato de `stage.contratos`, reconstruída a cada carga |
| `070_carga_atual.sql` | `dw.carga_atual` (data de referência) e `dw.carga_hist` (prova de reexecução) |

## Combinados
- A fato lê só `stage.contratos` (versão atual). Nunca `stage.contratos_hist`.
- Sem correspondência → membro `-1` (UG/órgão não encontrado, fornecedor não informado, data não informada). Data fora do calendário → `-2`.
- O período de análise **não** remove contratos: vira a flag `no_periodo`, e o filtro é aplicado no Power BI. Assim a fato sempre concilia com a stage.
- Códigos são texto (zeros à esquerda). Valores são `numeric` exatos.
- Validações do DW: `sql/90_validation/11` a `24`. Teste automatizado: `tests/test_dw_sql.py`.
