# Auto-Deploy Pull-Based (GitOps)

Este diretório contém a configuração para que o **próprio servidor** monitore o repositório no GitHub (`origin/main`) e atualize a produção automaticamente quando houver um novo commit — sem que o GitHub precise de acesso SSH ou credenciais do seu servidor.

## Como funciona com segurança

1. **Gate de CI (fail-closed):** antes de qualquer pull/build, o script consulta a GitHub API (`GET /repos/{owner}/{repo}/commits/{sha}/check-runs`) e só implanta o SHA se todos os checks obrigatórios estiverem `completed`/`success`: `Server Analyze & Test`, `Flutter Analyze & Test`, `Deploy Tests` ([`.github/workflows/ci.yml`](../.github/workflows/ci.yml)) e `Analyze (actions)`, `Analyze (c-cpp)`, `Analyze (java-kotlin)` ([`.github/workflows/codeql.yml`](../.github/workflows/codeql.yml)). Check pendente/ausente, API fora do ar, rate limit ou JSON inválido => não implanta, não avança o marcador e tenta de novo no próximo ciclo do timer (exit 0 aguardando; exit 1 se um check obrigatório falhou ou se os checks estão incompletos há mais de `GATE_STALE_SEC`, padrão 2h). Os jobs `Build Release *`/`Create GitHub Release`/`Generate Version` não bloqueiam: só rodam em push na `main` e uma falha de build macOS/APK não deve travar correção do servidor (a falha é registrada como aviso no log). Re-runs contam pela execução mais recente de cada check. Push só de documentação (`docs/**`, `*.md`) não gera check nenhum por `paths-ignore`; nesse caso específico o deploy é liberado se o diff inteiro for documentação e nenhum check presente tiver falhado (`ALLOW_DOCS_ONLY_NO_CHECKS=0` desliga a exceção).
2. **Sem credenciais expostas no GitHub:** o servidor apenas consulta o repositório remoto (`git fetch`). Como o repositório é público, não precisa nem de token de escrita.
3. **Lock de concorrência (`flock`):** evita que duas atualizações rodem ao mesmo tempo.
4. **Build antes do restart:** `docker compose build sdui-server` roda antes de substituir o container em produção. Se o build falhar, a versão antiga continua no ar.
5. **Verificação `/health`:** após subir o novo container, o script valida `http://127.0.0.1:${PORT}/health`.
6. **Retry com quarentena anti-flap:** o último commit implantado com sucesso fica em `/var/lib/acessilia-flutter/last-deployed`. Se build ou health falharem, o marcador não avança, mas o mesmo SHA **não** é retentado a cada 2 minutos (no caso do health isso derrubaria a produção em loop): ele fica em quarentena (`/var/lib/acessilia-flutter/last-failed`) por `DEPLOY_RETRY_COOLDOWN_SEC` (padrão 1h; build/migração/snapshot: `BUILD_RETRY_COOLDOWN_SEC`, padrão 15min), até um commit novo chegar ou o arquivo `last-failed` ser removido manualmente para forçar nova tentativa.
7. **Rollback automático:** antes do build, a imagem do container atual é etiquetada `acessilia-rfw-server:rollback`. Se o `/health` do novo container não responder, o script volta a imagem anterior (com o `docker-compose.yml` do commit anterior saudável, quando conhecido), reverifica o `/health` e mantém o marcador no commit anterior. Uploads e dados são bind mounts no host e nunca são apagados; antes do `up` um snapshot de `server/data` é guardado em `/var/lib/acessilia-flutter/backups/` (mantém os 3 mais recentes) para recuperação manual — ele nunca é restaurado automaticamente, para não perder escritas feitas durante a janela do deploy que falhou. Após deploy saudável, a imagem nova ganha a etiqueta `acessilia-rfw-server:last-healthy` (o `docker image prune` só remove imagens dangling, então as duas últimas saudáveis sobrevivem).
8. **Uploads persistentes:** `docker-compose.yml` monta `./server/uploads` em `/app/uploads` (e `./server/data` em `/app/data`), então arquivos enviados/processados sobrevivem à recriação do container. Antes do `up`, o script para o serviço e copia os uploads do container atual para `server/uploads/` sobrescrevendo arquivos parciais de tentativas anteriores (o container parado é a fonte da verdade) — isso migra os arquivos antigos que viviam só na camada gravável do container. Se a cópia falhar, o deploy aborta sem recriar o container, religa o serviço e o timer tenta de novo.

## Passo a passo no Servidor Linux

1. **Clone o repositório em `/opt/acessilia-flutter`:**
   ```bash
   sudo git clone https://github.com/A11yDevs/acessilia-flutter.git /opt/acessilia-flutter
   cd /opt/acessilia-flutter
   cp .env.example .env
   # Ajuste PORT apenas se 8080 já estiver em uso no host
   chmod +x deploy/auto-deploy.sh
   ```

2. **Suba o container inicial do servidor:**
   ```bash
   docker compose up -d --build
   ```

3. **Ative o verificador automático (Systemd Timer a cada 2 minutos):**
   ```bash
   sudo cp deploy/acessilia-flutter-deploy.service /etc/systemd/system/
   sudo cp deploy/acessilia-flutter-deploy.timer /etc/systemd/system/
   sudo systemctl daemon-reload
   sudo systemctl enable --now acessilia-flutter-deploy.timer
   ```

4. **Acompanhar logs:**
   ```bash
   journalctl -u acessilia-flutter-deploy.service -f
   ```

## Acesso externo em produção (Apache reverse proxy)

O firewall da rede libera apenas a porta **80** para fora e ela já é usada pelo Apache. Por isso o servidor RFW **não abre portas públicas**: ele fica em `127.0.0.1:${PORT}` e o Apache já existente encaminha um subcaminho.

- URL pública: `https://www.acessilia3.inf.ufg.br/app/`
- Mapeamento (o Apache remove o prefixo `/app/`):
  `https://www.acessilia3.inf.ufg.br/app/api/v1/screens/home` → `http://127.0.0.1:8080/api/v1/screens/home`
- Configuração de exemplo para colar no VirtualHost que atende o domínio: [`apache-acessilia.conf`](./apache-acessilia.conf).
- Habilite os módulos (Debian/Ubuntu): `sudo a2enmod proxy proxy_http headers` e recarregue o Apache.
- Health público: `https://www.acessilia3.inf.ufg.br/app/health`.
- Nenhuma porta nova precisa ser liberada no firewall; o Apache já é o ponto de entrada.

> Ajuste `PORT` no `.env` se `8080` já estiver em uso no host e mantenha a mesma porta no `ProxyPass` do Apache.
> Se o Apache rodar em container, `127.0.0.1` não funciona: coloque os serviços na mesma rede Docker e use `sdui-server:8080` no `ProxyPass`.

## Gate de CI: token, pré-requisitos e break-glass

- **Token opcional:** o repositório é público e a consulta de check-runs funciona sem token, mas o limite anônimo da GitHub API é 60 req/h por IP (com CI pendente, o timer consulta ~30/h). Defina `GITHUB_TOKEN` (somente leitura basta) no `.env` do servidor para elevar o limite. O token é passado ao `curl` via stdin, nunca em argv nem nos logs. `GH_TOKEN`/`DEPLOY_GITHUB_TOKEN` também são aceitos; `GITHUB_REPO=owner/repo` força o repositório (senão é derivado da URL do `origin`).
- **Pré-requisito no servidor:** `python3` **ou** `jq` instalados, para interpretar o JSON da API. Sem nenhum dos dois o gate falha fechado (não implanta) e registra o motivo no journal. Confira antes de subir esta versão: `command -v python3 jq`.
- **Checks obrigatórios configuráveis:** `REQUIRED_CHECKS="Nome 1,Nome 2"` no `.env` substitui a lista padrão (mantenha em sincronia com o ruleset abaixo).
- **Break-glass:** `DEPLOY_CI_GATE=off` no `.env` do servidor desliga o gate (ex.: GitHub API fora do ar e correção urgente); cada execução registra um ALERTA no log. Não defina isso no repositório. A quarentena continua valendo: remova `/var/lib/acessilia-flutter/last-failed` se precisar forçar a retentativa de um SHA que já falhou.
- **Bootstrap desta versão:** o script antigo, ainda instalado no servidor, não tem gate e vai dar pull nesta versão sem verificar CI. Antes de mergear a mudança que introduz o gate, confirme manualmente que o CI do SHA está verde — ou copie o novo `deploy/auto-deploy.sh` para o servidor à mão antes do merge. A partir daí, toda versão nova do script só chega ao servidor depois do gate (que roda antes do pull) e é reexecutada já com a lista de checks dela. **Exceção que exige preparo manual: remover um check obrigatório** (como o `Analyze (swift)`, removido em 29/12/2026 por decisão de Jonathan). O script antigo no servidor ainda exige o check removido, o SHA novo nunca o reporta e o gate congela o deploy antes do pull — o script novo nunca chega. Antes de mergear uma remoção dessas, defina no `.env` do servidor o override exato `REQUIRED_CHECKS="Server Analyze & Test,Flutter Analyze & Test,Deploy Tests,Analyze (actions),Analyze (c-cpp),Analyze (java-kotlin)"` (conferindo se já existe override com o check removido; override incompleto enfraquece o gate) ou copie o novo `auto-deploy.sh` à mão; depois do primeiro deploy, remova o override ou mantenha-o sincronizado com a lista padrão.

## Ruleset da `main` (proposta versionada; ruleset vivo já sem o Swift desde 29/12/2026)

[`github-ruleset-main.json`](./github-ruleset-main.json) é a proposta versionada de proteção da `main`, e [`apply-github-ruleset.sh`](./apply-github-ruleset.sh) a aplica **somente** quando um mantenedor rodar manualmente `--apply --yes` com token de administração (sem argumentos é dry-run, sem rede). Nada disso é executado pelo timer/auto-deploy.

O que a proposta contém:

- Bloqueio de deleção e de force-push (`deletion`, `non_fast_forward`) em `refs/heads/main`.
- PR obrigatório, com 1 aprovação, dismiss de reviews obsoletas, resolução de threads e merge/squash/rebase permitidos.
- Checks obrigatórios (mesmos contextos do gate de deploy, `integration_id: 15368` = app GitHub Actions) com branch atualizada (`strict_required_status_checks_policy`): `Server Analyze & Test`, `Flutter Analyze & Test`, `Deploy Tests`, `Analyze (actions)`, `Analyze (c-cpp)`, `Analyze (java-kotlin)`. Os jobs `Build Release *`/`Create GitHub Release`/`Generate Version` ficam fora porque só rodam em push na `main` — como required check eles nunca reportariam em PR e travariam todos os merges. `Coverage Report` fica fora por ser redundante com os testes e depender de artefatos.
- Bypass para o papel `admin` do repositório (`actor_id: 5`, `bypass_mode: always`), para o mantenedor não ficar travado pela própria regra (ex.: merge do próprio PR, que ele não pode aprovar). Isso significa que admin ainda consegue push direto sem checks — é exatamente por isso que o gate de deploy acima re-verifica o CI no servidor. Se a equipe crescer, considere trocar para `bypass_mode: pull_request` ou remover o bypass.

**Pré-requisitos antes de aplicar (importante):**

1. **PR só de documentação:** nem `ci.yml` nem `codeql.yml` têm `paths-ignore` em `pull_request` (só em `push`), então PR só-docs reporta todos os checks e não trava. A guarda da Etapa 10 (`deploy/tests/test-etapa10-ci-reprodutivel.sh`) falha se um `paths-ignore` voltar ao `pull_request` de qualquer workflow.
2. Confirme que os seis contextos já apareceram em PRs recentes com esses nomes exatos — em especial `Deploy Tests`, job novo da Etapa 10: aplicar o ruleset antes de ele ter rodado num PR travaria merges esperando um check que nunca reportou. Renomear job no workflow exige atualizar o JSON e o `REQUIRED_CHECKS` juntos; os testes em `deploy/tests/` guardam essa sincronia.
3. Com `strict_required_status_checks_policy`, PR precisa estar atualizado com a `main` para mergear; em semanas de muitos merges isso gera re-runs de CI — se virar gargalo, desligue o strict mantendo os checks obrigatórios.

## Testes do deploy

`bash deploy/tests/test-auto-deploy.sh` roda os cenários simulados (git real com origin local; `docker`/`curl`/GitHub API substituídos por stubs): CI verde/pendente/vermelho/ausente, exceção de docs, re-runs, paginação, rate limit, token fora de argv/log, break-glass, build falho, health falho com rollback e preservação de uploads/dados, quarentena e retentativa, migração de uploads falha, reexec do script atualizado e o ruleset proposto (contextos exatos + dry-run sem rede).

## Imagem não-root com binário compilado (etapa 9)

O `server/Dockerfile` é multi-stage: compila o servidor com
`dart build cli` (bundle AOT `/app/bin/server` + `/app/lib/*.so` com
os native assets do sqlite3 — `dart compile exe` não suporta build
hooks) e o runtime (`debian:stable-slim`, sem SDK Dart nem
código-fonte) roda como usuário **não-root** `10001:10001`, com
`HEALTHCHECK` executado pelo próprio binário
(`/app/bin/server --healthcheck` sonda `/healthz`, que
checa o banco, sem abrir o SQLite). O `docker-compose.yml` fixa o
mesmo `user:` (sobrescrevível por `SDUI_UID`/`SDUI_GID` no `.env`),
raiz somente leitura (`read_only` + tmpfs em `/tmp` e `/app/scratch`),
`cap_drop: ALL` e `no-new-privileges`. O `server/.dockerignore`
barra `data/`, `uploads/`, bancos e demais binários/artefatos do
contexto de build — dado de produção nunca entra na imagem.
`dart build cli` não aceita `--define`: `GIT_COMMIT_HASH`/`BUILD_TIME`
(build args do compose, exportados pelo auto-deploy) viram `ENV` da
imagem e o `/health` lê os dois do ambiente do processo.

**Transição:** os arquivos que a imagem antiga (root) criou nos bind
mounts passam ao novo dono automaticamente: o `auto-deploy.sh` faz
`chown -R $SDUI_UID:$SDUI_GID server/data server/uploads` com o
serviço parado, antes do snapshot e do `up`. Rollback para a imagem
antiga continua funcionando (root escreve em arquivo de qualquer
dono, e o rollback usa o compose do commit anterior). Se o chown
falhar, o deploy registra ALERTA e o healthcheck/rollback decidem.

**Migrations:** cada arquivo de `server/migrations/` roda na sua
própria transação junto do registro em `schema_migrations`, com
checksum SHA-256. Editar migration já aplicada aborta a subida
(checksum divergente) — crie uma nova. Linhas antigas sem checksum
são registradas na primeira subida (trust-on-first-use). Migration
que rebuilda tabela (`PRAGMA foreign_keys=OFF`, padrão 004/009) tem
o pragma honrado ao redor da transação e `foreign_key_check`
obrigatório antes do commit.

## Backup agendado banco + uploads (etapa 9)

`deploy/backup.sh` cria um `.tar.gz` único com snapshot consistente
do SQLite (API de backup online, seguro em WAL, **antes** da cópia
dos uploads), o restante de `server/data/` (sem `data/backups`
aninhado) e `server/uploads/` (sem `.tmp`), com manifesto SHA-256
por arquivo, checksum externo `.sha256`, permissão `600` e retenção
`BACKUP_KEEP` (padrão 14) em `/var/lib/acessilia-flutter/backups/`.

Instalação do agendamento (uma vez, no servidor):

```bash
sudo cp deploy/acessilia-backup.service deploy/acessilia-backup.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now acessilia-backup.timer
sudo systemctl start acessilia-backup.service   # primeiro backup agora
deploy/backup.sh list
deploy/backup.sh verify /var/lib/acessilia-flutter/backups/acessilia-backup-<...>.tar.gz
```

Enquanto o timer não estiver instalado, todo deploy registra um
ALERTA no journal lembrando. **Backup no mesmo host não é
recuperação de desastre:** copie `BACKUP_DIR` periodicamente para
fora do servidor (outra máquina/object storage) — o arquivo contém
hashes de senha, sessões e materiais, trate como segredo.

### Restore (testado localmente em `deploy/tests/test-etapa9-persistencia.sh`)

```bash
cd /opt/acessilia-flutter
docker compose stop sdui-server
sudo deploy/backup.sh restore /var/lib/acessilia-flutter/backups/acessilia-backup-<...>.tar.gz --yes
docker compose up -d
curl -fsS http://127.0.0.1:${PORT:-8080}/healthz
```

O restore verifica manifesto + integridade do banco antes de tocar
em qualquer coisa, recusa rodar com o container no ar, preserva o
estado atual em `/var/lib/acessilia-flutter/pre-restore-<timestamp>/`
(nunca apaga) e devolve `data/`/`uploads/` ao dono não-root
(`SDUI_UID`/`SDUI_GID` do ambiente, senão do `.env` do repo — o
restore manual e o timer não herdam o `.env` —, senão `10001`).
Apague o `pre-restore-*` manualmente só
depois de confirmar o serviço saudável.
