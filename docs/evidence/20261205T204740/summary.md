# Validação da carga 20261205T204740

| Consulta | Linhas | Resultado |
|---|---|---|
| 01_completude | 1 | passou |
| 02_ids_duplicados | 0 | passou |
| 03_soma_raw_vs_stage | 1 | passou |
| 04_join_ug | 1 | passou |
| 05_sem_ug | 4 | informativa |
| 06_ug_duplicadas | 5 | informativa |
| 07_rejeicoes | 0 | informativa |
| 08_datas_vazias | 0 | informativa |
| 09_reexecucao | 2 | informativa |
| 10_hash_sem_updated_at | 1 | informativa |
| 11_dw_contagem | 1 | passou |
| 12_dw_somas | 4 | passou |
| 13_dw_chave_fato | 0 | passou |
| 14_dw_chaves_orfas | 0 | passou |
| 15_dw_unicidade_dimensoes | 0 | passou |
| 16_dw_orgao_nao_encontrado | 1 | passou |
| 17_dw_zeros_esquerda | 0 | passou |
| 18_dw_orgao_contrato_x_ug | 6 | informativa |
| 19_dw_datas_incoerentes | 9 | informativa |
| 20_dw_valores_suspeitos | 7 | informativa |
| 20b_dw_maiores_contratos | 20 | informativa |
| 21_dw_recorte_periodo | 1 | passou |
| 22_dw_reexecucao | 1 | passou |
| 23_conciliacao_bi | 46 | informativa |
| 24_dw_parametros_usados | 11 | informativa |
