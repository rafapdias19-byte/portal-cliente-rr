# Portal RR — preparação Android 1.0

Branch de validação, sem alterações às fases 1–12, autenticação, SQL, MFA ou políticas RLS. Ícone provisório RR preto/dourado. O service worker não usa Cache API e não armazena respostas autenticadas, PDFs ou dados fiscais; operação online obrigatória.

## Verificação antes de produção
- Validar domínio HTTPS de preview e seus redirecionamentos OAuth autorizados no Supabase; não ampliar allowlist indiscriminadamente.
- DevTools > Application: manifesto, ícones 192/512, worker ativo; testar instalação pelo Chrome Android.
- Testar login Google, MFA, permissões admin/cliente, download PDF, logout e fases 1 a 12; testar offline e reconexão. Nenhuma informação confidencial deve aparecer offline após reabertura.
- Confirmar que o aplicativo não introduz cache de conteúdo autenticado; revisar armazenamento/sessão preexistentes do navegador separadamente.

## Distribuição direta aos clientes — sem loja de aplicativos
- Após validação e autorização de produção, compartilhar somente o endereço HTTPS oficial.
- Android: botão Instalar Portal RR ou menu do Chrome. iPhone: Safari > Compartilhar > Adicionar à Tela de Início. A disponibilidade do botão nativo depende do navegador.
- Confirmar que o botão desaparece no modo instalado, que as instruções manuais funcionam e que o fluxo de login e logout continua seguro.
- Não compartilhar o endereço de preview com clientes. Não gerar APK ou AAB. Não publicar na Google Play.
