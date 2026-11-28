#!/usr/bin/env bash
set -euo pipefail

# Pull-based auto-deploy for Acessilia RFW Server.
# Checks origin/main for new commits, builds the new Docker image BEFORE
# replacing the running container, and verifies /health after startup.

REPO_DIR="${REPO_DIR:-/opt/acessilia-flutter}"
BRANCH="${BRANCH:-main}"
LOCK_FILE="${LOCK_FILE:-/tmp/acessilia-flutter-deploy.lock}"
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

git fetch origin "$BRANCH" --quiet

LOCAL_HASH="$(git rev-parse HEAD)"
REMOTE_HASH="$(git rev-parse "origin/$BRANCH")"

if [[ "$LOCAL_HASH" == "$REMOTE_HASH" ]]; then
  exit 0
fi

echo "$LOG_PREFIX Novo commit detectado ($LOCAL_HASH -> $REMOTE_HASH). Atualizando..."

# Garante fast-forward limpo sem merge acidental
git pull --ff-only origin "$BRANCH"

# Constrói a nova imagem antes de reiniciar o container atual
echo "$LOG_PREFIX Construindo nova imagem Docker..."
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
  echo "$LOG_PREFIX Deploy concluído com sucesso! Commit ativo: $REMOTE_HASH"
else
  echo "$LOG_PREFIX ALERTA: /health não respondeu após o deploy do commit $REMOTE_HASH" >&2
  exit 1
fi

docker image prune -f >/dev/null 2>&1 || true
