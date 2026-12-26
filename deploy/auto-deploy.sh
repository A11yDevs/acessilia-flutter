#!/usr/bin/env bash
set -euo pipefail

# Pull-based auto-deploy for Acessilia RFW Server.
# Checks origin/main for new commits, builds the new Docker image BEFORE
# replacing the running container, and verifies /health after startup.
# Only advances the "last deployed" marker after a successful health check,
# so failed deploys are retried automatically on the next timer tick.
#
# Uploads persistentes: docker-compose.yml monta ./server/uploads em
# /app/uploads. Antes do `up`, os uploads do container atual sao copiados
# para server/uploads/ (o container parado e a fonte da verdade, entao a
# copia sobrescreve qualquer arquivo parcial de uma tentativa anterior).
# Na primeira vez isso migra os arquivos que viviam so na camada gravavel
# do container antigo; depois e no-op (mesmo diretorio nos dois lados).
# Se a copia falhar, o deploy aborta sem recriar o container.

REPO_DIR="${REPO_DIR:-/opt/acessilia-flutter}"
BRANCH="${BRANCH:-main}"
LOCK_FILE="${LOCK_FILE:-/tmp/acessilia-flutter-deploy.lock}"
STATE_DIR="${STATE_DIR:-/var/lib/acessilia-flutter}"
STATE_FILE="${STATE_FILE:-$STATE_DIR/last-deployed}"
LOG_PREFIX="[acessilia-flutter-deploy]"

exec 9>"$LOCK_FILE"
if ! flock -n 9; then
  echo "$LOG_PREFIX Outra execução já está em andamento. Saindo."
  exit 0
fi

cd "$REPO_DIR"

# Carrega variáveis de ambiente (ex.: PORT) se existir .env
if [[ -f ".env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source ".env"
  set +a
fi

PORT="${PORT:-8080}"

mkdir -p "$STATE_DIR" server/uploads
LAST_DEPLOYED="$(cat "$STATE_FILE" 2>/dev/null || true)"

git fetch origin "$BRANCH" --quiet

REMOTE_HASH="$(git rev-parse "origin/$BRANCH")"

# Só considera "já implantado" o último commit que passou no build E no health.
# Se um deploy falhar, o marcador não avança e o timer tenta de novo.
if [[ "$LAST_DEPLOYED" == "$REMOTE_HASH" ]]; then
  exit 0
fi

echo "$LOG_PREFIX Novo commit detectado (${LAST_DEPLOYED:-<nenhum>} -> $REMOTE_HASH). Atualizando..."

# Garante fast-forward limpo sem merge acidental
git checkout -- deploy/auto-deploy.sh 2>/dev/null || true
git pull --ff-only origin "$BRANCH"

# Se o pull trocou este script, reexecuta a versão nova do início, para
# nunca misturar metade do script antigo com metade do novo. O flock no
# fd 9 sobrevive ao exec, então a trava continua valendo.
if [[ -z "${ACESSILIA_DEPLOY_REEXEC:-}" ]]; then
  export ACESSILIA_DEPLOY_REEXEC=1
  exec /bin/bash "$REPO_DIR/deploy/auto-deploy.sh" "$@"
fi

# Captura commit hash e build time para injetar no build (health endpoint)
export GIT_COMMIT_HASH="$(git rev-parse --short HEAD)"
export BUILD_TIME="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

# Constrói a nova imagem ANTES de reiniciar o container atual
echo "$LOG_PREFIX Construindo nova imagem Docker (commit: $GIT_COMMIT_HASH, build: $BUILD_TIME)..."
docker compose build sdui-server

# Migração de uploads: para o serviço (sem copiar arquivo parcial nem
# aceitar upload que se perderia na recriação), copia /app/uploads do
# container atual para um staging no mesmo filesystem do repo e copia
# para server/uploads/ sobrescrevendo (container parado = fonte da
# verdade; um arquivo truncado de tentativa anterior é substituído).
# Qualquer falha aborta o deploy sem recriar o container e religa o
# serviço; o marcador não avança e o timer tenta de novo.
migrate_uploads() {
  docker inspect acessilia-rfw-server >/dev/null 2>&1 || return 0

  # Container rodando: distingue "sem /app/uploads" (nada a migrar, nem
  # para o serviço) de falha do docker exec (aborta sem parar/recriar).
  if [[ "$(docker inspect -f '{{.State.Running}}' acessilia-rfw-server 2>/dev/null)" == "true" ]]; then
    local probe
    probe="$(docker exec acessilia-rfw-server sh -c 'test -d /app/uploads && echo EXISTS || echo ABSENT' 2>/dev/null || true)"
    case "$probe" in
      ABSENT)
        echo "$LOG_PREFIX Container sem /app/uploads; nada a migrar."
        return 0
        ;;
      EXISTS) ;;
      *)
        echo "$LOG_PREFIX ALERTA: não consegui verificar /app/uploads no container; abortando sem recriar." >&2
        return 1
        ;;
    esac
  fi

  local staging
  staging="$(mktemp -d "$REPO_DIR/.uploads-migration.XXXXXX")"

  if ! docker compose stop sdui-server >/dev/null; then
    rm -rf "$staging"
    echo "$LOG_PREFIX ALERTA: não consegui parar o sdui-server; abortando sem recriar." >&2
    return 1
  fi

  if docker cp acessilia-rfw-server:/app/uploads/. "$staging/" 2>"$staging.err"; then
    if cp -a "$staging/." server/uploads/; then
      rm -rf "$staging" "$staging.err"
      echo "$LOG_PREFIX Uploads do container mesclados em server/uploads/."
      return 0
    fi
    echo "$LOG_PREFIX ALERTA: falha ao mesclar uploads em server/uploads/." >&2
  elif grep -qiE "no such|could not find" "$staging.err"; then
    # Container parado e sem /app/uploads: nada a migrar; o up sobe o serviço.
    rm -rf "$staging" "$staging.err"
    echo "$LOG_PREFIX Container sem /app/uploads; nada a migrar."
    return 0
  else
    cat "$staging.err" >&2
    echo "$LOG_PREFIX ALERTA: falha ao copiar uploads do container." >&2
  fi

  rm -rf "$staging" "$staging.err"
  docker compose start sdui-server >/dev/null 2>&1 || true
  echo "$LOG_PREFIX Deploy abortado sem recriar o container; nova tentativa no próximo ciclo." >&2
  return 1
}
migrate_uploads

# Sobe/reconcilia os serviços e remove containers órfãos (ex.: Caddy antigo).
# O Apache do host continua sendo o único ponto de entrada externo.
echo "$LOG_PREFIX Reiniciando serviço sdui-server na porta $PORT..."
docker compose up -d --remove-orphans

# Verifica saúde do serviço após subir (tenta por até 30s)
HEALTH_OK=0
for _ in $(seq 1 30); do
  if curl -fsS "http://127.0.0.1:${PORT}/health" >/dev/null 2>&1; then
    HEALTH_OK=1
    break
  fi
  sleep 1
done
if [[ "$HEALTH_OK" == "1" ]]; then
  printf '%s\n' "$REMOTE_HASH" > "$STATE_FILE.tmp"
  mv "$STATE_FILE.tmp" "$STATE_FILE"
  echo "$LOG_PREFIX Deploy concluído com sucesso! Commit ativo: $REMOTE_HASH"
else
  echo "$LOG_PREFIX ALERTA: /health não respondeu após o deploy do commit $REMOTE_HASH" >&2
  echo "$LOG_PREFIX O marcador $STATE_FILE não foi atualizado; nova tentativa no próximo ciclo." >&2
  exit 1
fi

docker image prune -f >/dev/null 2>&1 || true
