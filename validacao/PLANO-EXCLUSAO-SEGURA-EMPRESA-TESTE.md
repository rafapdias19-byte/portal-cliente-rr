# Exclusão segura de empresas de teste — validação
## Entregue nesta revisão
Consulta somente leitura de todas as FKs simples que referenciam rr_empresas.id e contagem de objetos no bucket rr-documentos por pasta. A interface não altera a rotina de exclusão existente. A função requer usuário autenticado, MFA AAL2, rr_admin() e empresa explicitamente marcada como teste, sem CNPJ. Dependências compostas exigem revisão manual.
## Condições para exclusão completa (ainda não implementada)
1. Ambiente de homologação isolado, com dados fictícios e arquivo de teste; sem conexão de escrita ao banco oficial.
2. Bloquear escritas concorrentes no cadastro em processo de limpeza, incluindo uploads, e rever dependências transitivas e tabelas sem FK.
3. Gerar backup independente, protegido e verificável dos registros e bytes dos arquivos; verificar recuperação e integridade antes de liberar exclusão.
4. Exibir contagem e exigir nome exato, motivo, MFA e autorização administrativa. Vincular a confirmação ao inventário e backup atualizados.
5. Remover arquivos somente pela API Storage (não executar DELETE em storage.objects), com operação idempotente e trilha de progresso. Se a remoção falhar, interromper e preservar capacidade de recuperação.
6. Revalidar escopo e dependências; limpar registros elegíveis em transação, manter auditoria privada e jamais apagar usuários de autenticação ou empresas reais por cascata.
7. Verificar ausência de registros/arquivos da empresa de teste, revalidar as fases 1–12 e atualizar o painel.
## Testes de aceite pendentes em homologação
- Anônimo e cliente sem permissão: negados. Admin sem AAL2: negado.
- Admin AAL2: diagnóstico apenas de empresa teste sem CNPJ; empresa real ou não marcada: negada.
- Empresa vazia: total zero; empresa com vínculos e arquivo: contagem correta.
- Falha de consulta: aviso e nenhuma mutação. Rotina anterior continua bloqueando registros vinculados.
- Alteração concorrente entre diagnóstico e exclusão: guarda existente deve bloquear.
- Verificar grants, RLS, auditoria e regressões.
## Implantação
Não aplicar o SQL de proposta automaticamente. A rotina de exclusão completa não está pronta. Não publicar na produção ou executar exclusão de dados com base neste PR.
Referência: https://supabase.com/docs/guides/storage/management/delete-objects
