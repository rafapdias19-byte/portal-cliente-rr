# Portal RR — preparação Android 1.0

Branch de validação, sem alterações às fases 1–12, autenticação, SQL, MFA ou políticas RLS. Ícone provisório RR preto/dourado. O service worker não usa Cache API e não armazena respostas autenticadas, PDFs ou dados fiscais; operação online obrigatória.

## Verificação antes de produção
- Validar domínio HTTPS de preview e seus redirecionamentos OAuth autorizados no Supabase; não ampliar allowlist indiscriminadamente.
- DevTools > Application: manifesto, ícones 192/512, worker ativo; testar instalação pelo Chrome Android.
- Testar login Google, MFA, permissões admin/cliente, download PDF, logout e fases 1 a 12; testar offline e reconexão. Nenhuma informação confidencial deve aparecer offline após reabertura.
- Confirmar que o aplicativo não introduz cache de conteúdo autenticado; revisar armazenamento/sessão preexistentes do navegador separadamente.

## Google Play — etapa posterior, não realizada
1. Escolher domínio definitivo sob controle do escritório e identificador de pacote (sugestão br.com.rrcontabilidade.portal).
2. Preparar TWA com Bubblewrap, SDK Android e target API exigida na data do envio (consultar Play Console). Gerar AAB assinado e guardar a chave de upload fora do GitHub.
3. Configurar /.well-known/assetlinks.json com SHA-256 real do certificado de assinatura do app no Play Console. Validar associação de domínio e login Google em aparelho real. Não usar fingerprint inventado.
4. Preparar política de privacidade/LGPD validada pelo responsável, formulário Data Safety, mecanismo de solicitação de exclusão de conta e dados quando aplicável, instruções de acesso ao revisor com conta de demonstração sem dados reais e teste interno.
5. Publicar somente após aprovação explícita e testes. Não há garantia de aprovação pelo Google.

Referências: https://developer.chrome.com/docs/android/trusted-web-activity/quick-start ; https://web.dev/articles/install-criteria ; https://support.google.com/googleplay/android-developer/answer/10144311
