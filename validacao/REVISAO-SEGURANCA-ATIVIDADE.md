# Revisão dos canais de atividade — proposta isolada

- Atividade registra a última transição; convites e eventos anteriores deixam de ser elegíveis mesmo após reativação. Histórico preservado, reenvio explícito pelo administrador necessário.
- Convites verificam empresa ativa na preparação, consulta de conta e aceitação; preparação/aceitação bloqueiam a linha da empresa durante a transação. E-mail já entregue não pode ser recolhido; acesso permanece controlado pelo banco.
- Fila proposta verifica atividade na criação, reserva e autorização de envio. Envios já aceitos pelo provedor ou em trânsito não são revogáveis; push tem texto neutro. Não enviar a fila nem usar SMTP real neste laboratório.
- Download confere acesso antes e depois; interface cliente revalida empresa aberta periodicamente e ao retornar ao aplicativo. Arquivos já baixados não podem ser recolhidos.
- Em instalações existentes, usar propostas de atualização das funções, não repetir CREATE TABLE. A fila é opcional: não instalar automaticamente. Validar grants e esquema efetivo antes de qualquer migração. A CI usa fixtures isoladas e não demonstra OAuth, SMTP, push real, PWA, URLs assinadas previamente emitidas ou compatibilidade integral de produção.
- Exigir backup criptografado verificado, plano de reversão, homologação do candidato via navegador e autorização específica para publicação/migração remota. Sem deploy automático nesta branch.
