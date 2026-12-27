# Política de segurança

## Reportar uma vulnerabilidade

Use o reporte privado do GitHub: aba **Security** do repositório →
**Report a vulnerability**. Não abra issue pública com detalhe
explorável (payload, rota, passo a passo) antes da correção estar
em produção — o servidor é público e o deploy é automático a
partir da `main`.

Inclua, se puder: rota/fluxo afetado, papel do usuário necessário
(anônimo, aluno, professor, admin), impacto e um exemplo mínimo
sem dados reais de terceiros.

## Versões suportadas

Só a `main` / release mais recente recebe correção. Release antiga
não é mantida: atualize antes de reportar, se o problema já tiver
sido corrigido.

## O que já é esperado (não é vulnerabilidade)

- Telas SDUI (`GET /api/v1/screens/<id>`) respondem sem login:
  são shells declarativos; os dados vêm de endpoints autenticados
  e escopados por papel/turma.
- `/health`, `/healthz`, `/openapi.json` e `/docs` são públicos
  por desenho.
- Contas de demonstração existem para desenvolvimento/teste
  (documentadas em `docs/README.md`); o que seria problema é
  conta demo ativa com privilégio em produção — isso, sim,
  reporte pelo canal privado.

## Segredos

Nunca commite `.env`, keystore (`*.jks`/`*.keystore`),
`key.properties` ou token. O `.gitignore` barra os padrões
conhecidos, mas ele não substitui conferir o diff antes do
commit. Vazou: rotacione o segredo primeiro, avise depois.
