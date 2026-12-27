# RR — validação do login por convite (27/12/2026)

Base: correcao-mfa-chave-estavel. Não publicar diretamente em produção. O branch main é anterior e a Vercel não retornou o projeto do portal na equipe consultada.

## Configuração em ambiente de teste
1. Replicar o esquema do portal em ambiente isolado com contas fictícias; não copiar dados fiscais reais.
2. Ajustar as credenciais públicas do frontend para o ambiente de teste e executar rr-login-convites-validacao.sql. Não executar no banco produtivo antes da validação.
3. Publicar a Edge Function rr-convidar-cliente com RR_PORTAL_ORIGIN igual à origem HTTPS exata do frontend (sem barra final). As chaves de serviço ficam somente no servidor. Manter validação do token via getUser e rr_admin.
4. No Supabase Auth, habilitar e-mail/senha, manter confirmação de e-mail e desabilitar novos cadastros públicos. Validar que convites administrativos e Google de contas existentes continuam funcionando. Configurar Site URL e redirect URLs exatas.
5. Configurar SMTP próprio, remetente RR e os modelos de e-mail abaixo. Não mudar os templates do projeto produtivo antes de publicar uma versão compatível.
6. Conferir service worker, cache, instalação PWA e entrega das notificações.

### Invite user
Assunto: Você recebeu um convite para o Portal RR
HTML:
<h2>RR Contabilidade Administrativa</h2>
<p>Você recebeu um convite para acessar o Portal do Cliente RR. Defina sua senha para acessar sua empresa.</p>
<p><a href="{{ .RedirectTo }}?token_hash={{ .TokenHash }}&amp;type=invite">Aceitar convite</a></p>
<p>Se não esperava este convite, ignore a mensagem ou fale com a RR.</p>

### Reset password
Assunto: Portal RR — Defina ou recupere sua senha
HTML:
<h2>RR Contabilidade Administrativa</h2>
<p>Use o link para definir ou recuperar sua senha do portal. Se não reconhece esta solicitação, ignore a mensagem.</p>
<p><a href="{{ .RedirectTo }}?token_hash={{ .TokenHash }}&amp;type=recovery">Definir senha</a></p>

Os links usam token_hash e confirmação manual; não armazenar tokens em logs. A autorização pendente dura 7 dias, mas o link de autenticação tem a validade independente configurada no Supabase. Reenvio deve emitir novo link. Para contas já confirmadas, a função envia um link de definição/recuperação de senha sem criar novo UUID.

## Testes obrigatórios antes da publicação
- Administrador AAL1 não envia convite, não vê lista de convites e não edita dados; AAL2 autorizado.
- Cliente sem convite não acessa empresas; convite de A não libera B; cliente não pode enviar/alterar/revogar convites.
- Convite novo: receber e-mail em endereço de teste, confirmar, criar senha, vincular empresa, sair e entrar por senha.
- Conta antiga Google: recuperar senha, manter UUID e vínculos; confirmar login existente.
- Convite vencido, cancelado, reenvio e falha SMTP; confirmar que convite cancelado não cria vínculo.
- Remover vínculo e verificar bloqueio imediato no banco, inclusive documentos, mensagens e relatórios.
- Notificações push com cliente AAL1 e isolamento dos endpoints.
- Testar recuperação em outro aparelho, link expirado, senha inválida, PWA e cache.
- Revisar funções SECURITY DEFINER, políticas RLS e alertas do Supabase; conferir rollback e backup.

Verificações feitas nesta etapa: leitura do esquema existente (UUIDs confirmados), revisão das regras rr_admin/rr_acesso, verificação de sintaxe do JavaScript. Testes reais de Auth, SMTP, SQL novo e deploy ainda pendentes. Nenhum convite real enviado.
