# RR — validação do login por convite (27/12/2026)

Base: correcao-mfa-chave-estavel. Não publicar diretamente em produção. O branch main é anterior e a Vercel não retornou o projeto do portal na equipe consultada.

## Configuração em ambiente de teste
1. Replicar o esquema do portal em ambiente isolado com contas fictícias; não copiar dados fiscais reais.
2. Ajustar as credenciais públicas do frontend para o ambiente de teste e executar rr-login-convites-validacao.sql. Não executar no banco produtivo antes da validação.
3. Publicar a Edge Function rr-convidar-cliente com RR_PORTAL_ORIGIN igual à origem HTTPS exata do frontend (sem barra final). As chaves de serviço ficam somente no servidor. Manter validação do token via getUser e rr_admin.
4. No Supabase Auth, habilitar e-mail/senha, manter confirmação de e-mail e desabilitar novos cadastros públicos. Validar que convites administrativos e Google de contas existentes continuam funcionando. Configurar Site URL e redirect URLs exatas: https://<origem-de-teste>/ e https://<origem-de-teste>/index.html. O segundo caminho é usado na recuperação, inclusive para identificar retornos PKCE legados. Não usar wildcard aberto.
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

Os links novos usam token_hash e confirmação manual; o portal também trata retornos legados com fragmento invite/recovery e código PKCE no caminho de recuperação. O token é removido da URL antes da inicialização do SDK. A confirmação só permite trocar a senha da sessão retornada e validada pelo Auth. No login por senha, convites pendentes válidos para o e-mail verificado também podem ser aceitos (para recuperar vínculos se houve interrupção do primeiro acesso). não armazenar tokens em logs. A autorização pendente dura 7 dias, mas o link de autenticação tem a validade independente configurada no Supabase. Reenvio deve emitir novo link. Para contas já confirmadas, a função envia um link de definição/recuperação de senha sem criar novo UUID.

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

## Revisão de 28/12/2026
- Base: validacao-login-convites-rr, que contém também PWA, mensagens, filtro por empresa e correção do MFA. A main divergiu apenas pela inclusão de dois ícones na raiz do repositório; manter esses arquivos ao integrar.
- Corrigidos delimitadores SQL de rr_convite_conta e tratamento de retorno de convite/recuperação, inclusive verificação da identidade antes de salvar a senha.
- Não testar com dados reais nem implantar função/migração no projeto produtivo. A branch ainda aponta para a configuração pública do projeto original: substituir URL/chave por projeto de teste antes de publicar preview para testes funcionais.
- Verificar separadamente reenvio para conta não confirmada, links antigos e cancelados, recuperação em outro navegador com token_hash, e usuário administrativo sem AAL2.

### Resultados desta revisão
- Sintaxe JavaScript: aprovada.
- 9/9 testes simulados do reconhecimento de links: aprovados (token hash, fragmento, PKCE, OAuth normal e entradas incompletas ou inválidas).
- 7/7 testes simulados dos handlers de confirmação/senha: aprovados (incluindo sessão errada, troca de identidade, senha divergente e falha do RPC).
- Bloco dos módulos de negócio preservado byte a byte em relação à branch de validação anterior. Delimitadores SQL conferidos; execução SQL e testes Auth/SMTP reais ainda pendentes.
- Nenhuma alteração na main, no banco de produção, nos modelos de e-mail ou nas funções implantadas. Não promover até executar testes completos em ambiente isolado.
