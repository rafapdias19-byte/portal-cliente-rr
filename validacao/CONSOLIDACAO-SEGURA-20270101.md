# Consolidação segura — 01/01/2027

- Base oficial: `2313c5b7c85776f1ca0ae892ec3ba9f4b65de430`.
- Candidato de alertas: `027a2f10f41565939a22a2f6ae56772017c83eac`; execução 53159447395 concluída com três jobs aprovados em laboratório.
- Consolidação: `c322900f89e96eef7997b46db0798ad8310fd992`, com ambos os pais. Todos os caminhos da árvore oficial estão presentes; as alterações comuns em index.html, workflow e vercel.json foram comparadas. A árvore consolidada preserva os 56 arquivos do candidato, com modificações apenas no filtro de branch do CI e no bloqueio explícito de deploy automático. Este registro é adicional.
- Branch `consolidacao-segura-20270101`: exclusivamente homologação, sem autorização de merge na main, promoção, deploy manual, migração remota, envio real de e-mails/push ou exclusão de empresas reais.

## Critérios de aceitação
1. Nova execução dos três jobs de CI no commit final; conferir logs, falhas e etapas ignoradas.
2. Antes de qualquer liberação, seguir `PLANO-LIBERACAO-REVERSAO-20270101.md`, verificar backup criptografado e restauração, compatibilidade de schema, privilégios e canais.
3. A aprovação em laboratório não comprova OAuth, SMTP ou entrega real de push. Testes reais somente com autorização, conta e empresa de teste.
4. O conector da Vercel não retornou o projeto oficial; a imagem da produção informa `2313c5b`, sem confirmação independente por API. Resolver acesso ao projeto oficial antes de publicar. Não alterar outro projeto.
