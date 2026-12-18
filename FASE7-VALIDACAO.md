# Homologação da Fase 7 — DRE gerencial

Não aplicar diretamente à produção sem validar em ambiente de teste. O portal atual já tem as fases 1–6.

## Banco de dados
1. Confirmar que rr_empresas.id é text e que rr_admin() exige MFA AAL2; confirmar que rr_acesso(text) só concede acesso a vínculo válido ou administrador autorizado.
2. Executar supabase/migrations/20261218000000_rr_fase7_dre.sql em homologação, sem dados reais.
3. Testar sessões: anônimo sem leitura/escrita; cliente A só lê publicado da própria empresa; cliente B não lê A; cliente A não insere/atualiza; administrador sem AAL2 não grava; administrador AAL2 grava e publica.
4. Verificar que rascunhos não aparecem para clientes, publicação aparece e troca de empresa limpa a tela. Verificar acesso após remoção de vínculo, saída e troca de conta. Não inserir dados reais até validar.

## Interface
- Em uma empresa de teste, competência de teste: receita 100000, deduções 8000, custos 60000, despesas operacionais 20000, outras receitas 1000, outras despesas 500, IRPJ/CSLL 2500. Esperado: receita líquida 92000, lucro bruto 32000, resultado operacional 12000, resultado antes de IRPJ/CSLL 12500, resultado líquido 10000, margem 10,87%.
- Salvar rascunho, consultar novamente, publicar, acessar como cliente vinculado, conferir impressão/PDF e histórico.
- Testar resultado negativo e receita líquida zero, arredondamento, troca de competência e empresa, erro de rede e persistência após novo login.
- Retestar login/MFA, documentos, obrigações e notificações Fase 6.
- O histórico mostra até 12 competências publicadas até a competência selecionada; competências sem DRE não são tratadas como zero.
- Os valores são informados pelo escritório; não há integração automática com lançamentos contábeis. A impressão é pelo navegador.

## Publicação
Confirmar projeto Vercel proprietário de portal-cliente-rr-tr6g.vercel.app, repositório e branch de produção. Validar preview com Supabase de homologação e OAuth autorizado para o preview. Aplicar migração em produção somente após os testes e backup; então integrar a branch main e verificar implantação e login. Não trocar domínio ou criar projeto duplicado. Se a publicação falhar, manter frontend anterior; não apagar a tabela sem backup.
