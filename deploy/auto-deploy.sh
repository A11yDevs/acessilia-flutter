#!/usr/bin/env bash
set -euo pipefail

# Pull-based auto-deploy for Acessilia RFW Server.
# Checks origin/main for new commits, builds the new Docker image BEFORE
# replacing the running container, and verifies /health after startup.
# Only advances the "last deployed" marker after a successful health check,
# so failed deploys are retried automatically on the next timer tick.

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

mkdir -p "$STATE_DIR"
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
# Remove mudanças locais não trackeadas que possam impedir o pull
git clean -fd deploy/auto-deploy.sh 2>/dev/null || true
git checkout -- deploy/auto-deploy.sh 2>/dev/null || true
git pull --ff-only origin "$BRANCH"

# Captura commit hash e build time para injetar no build (health endpoint)
export GIT_COMMIT_HASH="$(git rev-parse --short HEAD)"
export BUILD_TIME="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

# Constrói a nova imagem ANTES de reiniciar o container atual
# Passa GIT_COMMIT_HASH e BUILD_TIME como build args para o health endpoint
echo "$LOG_PREFIX Construindo nova imagem Docker (commit: $GIT_COMMIT_HASH, build: $BUILD_TIME)..."
docker compose build sdui-server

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
