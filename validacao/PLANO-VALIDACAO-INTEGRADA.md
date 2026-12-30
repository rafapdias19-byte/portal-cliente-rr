# Validação integrada — gestão administrativa RR

## Diagnóstico em 29/12/2026
- O projeto do portal possui 13 tabelas rr_* em public.
- O histórico de migrações retornou somente rr_f6_1_push_dispositivos e rr_convites_implantacao_projeto_correto.
- O catálogo de branches informa apenas main com MIGRATIONS_FAILED. Não há branch independente confirmada.
- O outro projeto possui 5 tabelas rr_*; sua finalidade e autorização para testes não foram confirmadas. Não utilizá-lo para mutações.
- A divergência entre o esquema existente e o histórico sugere baseline incompleta; a causa exata do erro de migração ainda requer logs.
- Sintaxe do JavaScript principal, totais de pendências (canceladas/substituídas excluídas) e três cenários de filtros foram verificados em teste isolado, sem banco.
- Reproduzir com: node validacao/teste-gestao-estatico.mjs

## Ordem de liberação
1. Verificar backup externo e reconstruir baseline **somente de esquema**, incluindo funções, grants, RLS, constraints, índices, triggers e storage. Não exportar dados reais para GitHub. Não marcar migrações como aplicadas sem verificar equivalência.
2. Restaurar em banco descartável isolado, com usuários e empresas sintéticos. Se houver custo de branch, obter aprovação explícita.
3. Aplicar propostas SQL apenas no ambiente isolado: empresas teste, empresas atividade, obrigações, alertas. Confirmar grants e RLS após cada etapa.
4. Testar acesso anônimo, cliente AAL1/AAL2, admin AAL1/AAL2 e isolamento por empresa. Testar também convites, URLs assinadas, push e filas antigas, pagamentos simultâneos, histórico e rollback.
5. Validar atualização de agenda (documentos e obrigações), cancelamento/substituição sem duplicidade, filtros, exclusão bloqueada por vínculos, reativação e todas as 12 fases.
6. Reconciliar divergência com main, executar testes de regressão e revisar PR 18 antes de merge ou publicação. Não publicar automaticamente.

Nenhuma alteração no banco de produção foi executada nesta etapa. Este documento não certifica a segurança nem a prontidão da versão.
