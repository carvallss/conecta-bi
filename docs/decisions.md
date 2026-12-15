# Registro de decisões

Uma linha por decisão. Status `pendente` = ainda depende de alguém.

| Data | Decisão | Responsável | Motivo | Status |
|---|---|---|---|---|
| 2026-12-05 | PostgreSQL (instalador Windows) para raw, stage e DW | Engenheiro | Conector nativo no Power BI e NUMERIC exato. Custo: cada integrante instala o PostgreSQL | decidida |
| 2026-12-05 | Toda carga lê a API inteira (cerca de 2 h, medido na 1ª carga completa). O período de análise é aplicado no DW | Engenheiro | O filtro por data de assinatura perde contratos sem data, e trocar o período exigiria baixar tudo de novo | decidida |
| 2026-12-05 | Carga parcial pelo filtro de assinatura só se a frequência de atualização exigir | Engenheiro | A atualização combinada é diária, e 2 h cabem numa execução noturna | decidida |
| 2026-12-05 | Atualização uma vez ao dia, com agendamento a configurar depois | Equipe | Combinado no grupo | decidida |
| 2026-12-05 | Os arquivos raw `.json.gz` nunca são alterados. O load lê só os arquivos | Engenheiro | Reprocessar sem chamar a API e servir de evidência | decidida |
| 2026-12-05 | A tabela `raw_contratos` guarda só a carga atual (TRUNCATE a cada load) | Engenheiro | Evita cerca de 1,5 GB a mais por carga. As cargas anteriores ficam nos arquivos | decidida |
| 2026-12-05 | Python só move dados e registra. Toda regra fica em SQL | Engenheiro | O Analista de Dados é dono das regras | decidida |
| 2026-12-05 | A stage atualiza um contrato só se o `updated_at` recebido for mais novo | Engenheiro | É a regra mais simples. O risco é medido em `90_validation/10` | decidida (12/12): mantida; se a validação 10 > 0 na 2ª carga, passa a usar `row_hash` |
| 2026-12-05 | Histórico em `stage_contratos_hist`, com chave (id, row_hash) | Engenheiro | O enunciado pede para preservar o histórico sem somar versões. Plano B: sem histórico | decidida (12/12): mantida; o DW não lê o histórico |
| 2026-12-05 | Valores em `numeric` sem escala (exato, sem arredondar) | Engenheiro | A API traz valores com casas decimais variadas. `NUMERIC(18,2)` arredondaria | decidida |
| 2026-12-05 | Sem requisições em paralelo | Engenheiro | 2 h sequenciais cabem na carga diária. O limite de requisições da API não é documentado | decidida |
| 2026-12-05 | O cadastro do S3 é de unidades gestoras (link público, CSV, uma linha por UG por ano, 2022 a 2026). O download é feito pela URL, sem credencial | Engenheiro | Arquivo enviado pelo mentor | decidida |
| 2026-12-05 | Contrato e UG são ligados por `cod_gestora` = `codigo`, e vale a versão do **ano mais recente** de cada UG | Engenheiro | Num teste com 4.000 contratos, ~100% ligaram pela UG e 69,6% pelo `cod_orgao`. Deduplicar por ano evita multiplicar os contratos por até 5 | decidida (12/12): SCD tipo 1 |
| — | Nome do órgão: o arquivo só traz `codigoorgao`, sem descrição | Analista de Dados | Regra: nome manual (`005_orgao_nome_manual.sql`) → título da UG de administração direta (menor código) → "Órgão <código>" | decidida (12/12); valor de `orgao_tipos_adm_direta` **a confirmar** (consulta 5a) |
| — | Período de análise | Mentor e equipe | Contratos assinados de 01/01/2022 até a data da carga (mesmo intervalo do cadastro de UGs). Aplicado como flag `no_periodo` | decidida (12/12) |
| — | Significado de `cpf_cnpj_financiador` (é o documento do fornecedor?) | Analista de Dados | Sim, se > 95% com 11/14 dígitos e um nome por documento; senão, chave pelo nome normalizado (`fornecedor_chave`) | decidida (12/12); critério **a conferir** (consultas 3a a 3d) |
| 2026-12-06 | Tabelas separadas nos schemas `load`, `raw` e `stage`, sem o prefixo no nome (`stage.contratos`) | Engenheiro | Organização: o Analista e o Power BI veem cada camada separada. O DW vai para o schema `dw` | decidida |
| 2026-12-12 | DW em esquema estrela no schema `dw`: `fato_contrato` (1 linha por contrato) + `dim_ug`, `dim_fornecedor`, `dim_classificacao`, `dim_data` | Analista de Dados | Granularidade de contrato impede duplicar valores; formato ideal para o Power BI | decidida |
| 2026-12-12 | Fato reconstruída a cada carga; dimensões com upsert pela chave natural | Analista de Dados | Reexecução não duplica nada e as chaves `sk_*` ficam estáveis para o PBIX | decidida |
| 2026-12-12 | "Valor contratado" = `valor_contrato`. `valor_pago` e `valor_atualizado` fora dos indicadores até passarem no critério da consulta 4 | Analista de Dados | Enunciado: valor contratado não é valor pago | decidida; liberação **a conferir** |
| 2026-12-12 | Data da análise temporal = `data_assinatura` | Analista de Dados | Quase todo contrato tem; `data_publicacao_doe` tem 72.519 vazios | decidida |
| 2026-12-12 | Vencimento: contratos vigentes, `data_termino` vs data de referência da carga, faixas 30/60/90 dias | Analista de Dados e BI | Número reproduzível (não muda sozinho a cada dia) | decidida; lista de situações vigentes **a confirmar** (consulta 7) |
| 2026-12-13 | Regras do DW centralizadas em `sql/30_dw/000_parametros.sql` (`dw.parametros`) | Analista de Dados | Mudar uma regra = trocar um valor e rodar o load | decidida |
