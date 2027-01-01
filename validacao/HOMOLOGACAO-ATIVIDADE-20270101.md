# Validação integrada de atividade — 01/01/2027

Branch de validação, sem autorização para publicação ou execução SQL remota.

- Base: PR #22, commit 01c5c7fb4ea0e28c77bd3bfd8e5307472f8b7116.
- Evidência: [laboratório nº 8](https://github.com/rafapdias19-byte/rr-backup-supabase/actions/runs/53094316484), commit 86a79aa67f99d39e2d2b49896a945a48700b4b4c.
- O SQL de proposta é textualmente igual ao executado pelo laboratório, após a troca dos quatro delimitadores de função por $rr$. Continua em validacao/, fora de migrações automáticas.
- O index.html do PR e o do laboratório têm 1631 linhas; diferem somente nas três linhas de inicialização/carregamento do SDK, PWA e conexão local. O HTML do portal permanece inalterado.
- A branch conserva todo o PR #22. O workflow existente é disparado também nesta branch, com PostgreSQL e Supabase descartáveis e fixtures fictícias. O teste sintético lê o arquivo de proposta diretamente. A configuração Vercel desabilita a implantação automática desta branch.
- O resultado do laboratório não equivale ao resultado do novo commit: verificar os três jobs da CI. A CI estrutural/sintética não substitui nova homologação de navegador/API integral do candidato.

## Evidências e limites
Laboratório nº 8: assinatura, permissões e cache PostgREST; sondagem inválida sem mutação; MFA, clientes e anônimos bloqueados; motivo, concorrência, isolamento, histórico, Storage e auditoria; inativação e reativação via API e navegador; regressão dos fluxos e interface mobile.

Pendências: revisão dos serviços com service_role, convites, fila de push, URLs assinadas existentes, integração PWA, OAuth Google, email, entrega push, download via navegador e motor tributário. Exigir revisão de segurança, backup verificado, plano de reversão e autorização específica antes de qualquer mudança em produção. Não executar exclusão real ou migração automaticamente.
