# Validação — filtro por empresa e mensagens
Base: versão PWA app-android-playstore. Sem alteração de produção.
1. Executar a migração SQL em Supabase de homologação (não aplicar automaticamente a produção).
2. Conferir que rr_admin() exige AAL2 e que rr_vinculos permite consulta do próprio vínculo. Testar com dois clientes de empresas distintas e administrador com e sem AAL2.
3. Admin: escolher empresa A, conferir lista, documentos, vencimentos e seletores das fases 3–12; usar botões de consulta. Trocar para B e verificar que resultados anteriores são limpos. Voltar a todas.
4. Cliente A: enviar texto, conferir histórico e caixa administrativa; cliente B não pode ler nem enviar para A, inclusive pela API. Testar revogação de vínculo, tentativa de falsificar remetente/data e acesso anônimo (bloqueado).
5. Conferir login, MFA, logout, todas as fases e PWA antes de promover. Não há resposta, push ou WhatsApp nesta versão; mensagens recebidas aparecem ao atualizar o painel. Limite de 100 empresas conforme versão existente e últimas 100 mensagens.
