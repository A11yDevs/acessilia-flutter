#!/usr/bin/env bash
set -euo pipefail

# Backup agendado (etapa 9): banco SQLite + uploads num único
# .tar.gz com manifesto SHA-256, e restore testável a partir dele.
#
#   deploy/backup.sh create            # cria (uso do timer systemd)
#   deploy/backup.sh verify <arquivo>  # confere manifesto + integridade
#   deploy/backup.sh restore <arquivo> --yes
#   deploy/backup.sh list
#
# Consistência sem parar o serviço: o banco é copiado com a API de
# backup online do SQLite (sqlite3 .backup ou python3), nunca com cp
# do arquivo vivo em WAL. O snapshot do banco vem ANTES da cópia dos
# uploads: assim todo arquivo referenciado pelo banco já existe (ou
# nasce durante a cópia e entra nela); o inverso poderia deixar o
# banco apontando para upload que ainda não foi copiado. Arquivos
# apagados entre o snapshot e a cópia são a única janela residual.
#
# O arquivo contém hashes de senha, sessões e materiais: nasce com
# umask 077 / chmod 600. Backup no mesmo host NÃO é recuperação de
# desastre: copie BACKUP_DIR para fora do servidor (ver
# deploy/README.md).
#
# Variáveis: REPO_DIR, STATE_DIR, BACKUP_DIR, BACKUP_KEEP (padrão
# 14), SDUI_UID/SDUI_GID (dono após restore; ambiente, senão .env do
# repo, senão 10001),
# BACKUP_SKIP_SERVICE_CHECK=1 (só para teste local sem Docker).

umask 077

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="${REPO_DIR:-$(cd "$SCRIPT_DIR/.." && pwd)}"
STATE_DIR="${STATE_DIR:-/var/lib/acessilia-flutter}"
BACKUP_DIR="${BACKUP_DIR:-$STATE_DIR/backups}"
BACKUP_KEEP="${BACKUP_KEEP:-14}"
SDUI_UID="${SDUI_UID:-}"
SDUI_GID="${SDUI_GID:-}"
# SDUI_UID/GID customizados vivem no .env do repo (compose e
# auto-deploy leem de lá); o timer systemd e um restore manual não
# herdam esse ambiente. Lê só essas duas linhas do .env, sem source
# (o token do webhook não entra no processo de backup). Variável já
# presente no ambiente vence o .env.
if [[ ( -z "$SDUI_UID" || -z "$SDUI_GID" ) && -f "$REPO_DIR/.env" ]]; then
  env_uid="$(sed -n 's/^SDUI_UID=//p' "$REPO_DIR/.env" | tail -1 | tr -d '[:space:]"')"
  env_gid="$(sed -n 's/^SDUI_GID=//p' "$REPO_DIR/.env" | tail -1 | tr -d '[:space:]"')"
  SDUI_UID="${SDUI_UID:-$env_uid}"
  SDUI_GID="${SDUI_GID:-$env_gid}"
fi
SDUI_UID="${SDUI_UID:-10001}"
SDUI_GID="${SDUI_GID:-10001}"
DATA_DIR="${DATA_DIR:-$REPO_DIR/server/data}"
UPLOADS_DIR="${UPLOADS_DIR:-$REPO_DIR/server/uploads}"
DB_FILE="${DB_FILE:-$DATA_DIR/database.sqlite}"
CONTAINER_NAME="${CONTAINER_NAME:-acessilia-rfw-server}"
LOCK_FILE="${BACKUP_LOCK_FILE:-$STATE_DIR/backup.lock}"
PREFIX="acessilia-backup"

log() { echo "[acessilia-backup] $*"; }
die() { echo "[acessilia-backup] ERRO: $*" >&2; exit 1; }

[[ "$BACKUP_KEEP" =~ ^[0-9]+$ && "$BACKUP_KEEP" -ge 1 ]] \
  || die "BACKUP_KEEP inválido: $BACKUP_KEEP (mínimo 1)"

acquire_lock() {
  mkdir -p "$STATE_DIR" "$BACKUP_DIR"
  exec 9>"$LOCK_FILE"
  flock -n 9 || die "outra execução de backup/restore em andamento"
}

# Cópia consistente do SQLite: .backup (online, WAL-safe).
sqlite_backup() { # origem destino
  if command -v sqlite3 >/dev/null 2>&1; then
    sqlite3 "$1" ".backup '$2'"
  elif command -v python3 >/dev/null 2>&1; then
    python3 - "$1" "$2" <<'PYEOF'
import sqlite3, sys
src = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True)
dst = sqlite3.connect(sys.argv[2])
with dst:
    src.backup(dst)
dst.close(); src.close()
PYEOF
  else
    die "nem sqlite3 nem python3 encontrados; sem cópia consistente do banco"
  fi
}

sqlite_integrity() { # arquivo -> 0 se íntegro
  if command -v sqlite3 >/dev/null 2>&1; then
    [[ "$(sqlite3 "$1" 'PRAGMA integrity_check;' 2>/dev/null)" == "ok" ]]
  elif command -v python3 >/dev/null 2>&1; then
    python3 - "$1" <<'PYEOF'
import sqlite3, sys
con = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True)
row = con.execute("PRAGMA integrity_check").fetchone()
sys.exit(0 if row and row[0] == "ok" else 1)
PYEOF
  else
    die "nem sqlite3 nem python3 encontrados; não consigo verificar o banco"
  fi
}

cmd_create() {
  acquire_lock
  [[ -f "$DB_FILE" ]] || die "banco não encontrado: $DB_FILE"
  [[ -d "$UPLOADS_DIR" ]] || die "uploads não encontrados: $UPLOADS_DIR"

  local ts staging archive
  ts="$(date -u +%Y%m%dT%H%M%SZ)"
  archive="$BACKUP_DIR/$PREFIX-$ts.tar.gz"
  [[ ! -e "$archive" ]] || die "backup já existe: $archive"
  staging="$(mktemp -d "$BACKUP_DIR/.staging.XXXXXX")"
  # shellcheck disable=SC2064
  trap "rm -rf '$staging'" EXIT

  mkdir -p "$staging/data" "$staging/uploads"

  # 1) Banco consistente primeiro (ver cabeçalho).
  sqlite_backup "$DB_FILE" "$staging/data/database.sqlite"
  sqlite_integrity "$staging/data/database.sqlite" \
    || die "snapshot do banco falhou no integrity_check; backup abortado"

  # 2) Restante de data/ (vozes do Piper etc.), sem WAL/SHM vivos e
  #    sem data/backups (backups quentes do app: aninhar só incha).
  (cd "$DATA_DIR" && tar --exclude='./database.sqlite' \
      --exclude='./database.sqlite-wal' --exclude='./database.sqlite-shm' \
      --exclude='./database.sqlite-journal' --exclude='./backups' \
      -cf - .) | (cd "$staging/data" && tar -xf -)

  # 3) Uploads (sem temporários de upload em andamento).
  (cd "$UPLOADS_DIR" && tar --exclude='./.tmp' -cf - .) \
    | (cd "$staging/uploads" && tar -xf -)

  # Manifesto: metadados + SHA-256 de cada arquivo.
  {
    echo "format=1"
    echo "created_at=$ts"
    echo "repo_dir=$REPO_DIR"
    if git -C "$REPO_DIR" rev-parse HEAD >/dev/null 2>&1; then
      echo "git_commit=$(git -C "$REPO_DIR" rev-parse HEAD)"
    fi
    (cd "$staging" && find data uploads -type f -print0 \
      | sort -z | xargs -0 sha256sum) \
      | sed 's/^/sha256 /'
  } > "$staging/MANIFEST.txt"

  tar -czf "$archive.tmp" -C "$staging" MANIFEST.txt data uploads
  chmod 600 "$archive.tmp"
  mv "$archive.tmp" "$archive"
  (cd "$BACKUP_DIR" && sha256sum "$(basename "$archive")") \
    > "$archive.sha256"
  chmod 600 "$archive.sha256"
  log "backup criado: $archive ($(du -h "$archive" | cut -f1))"

  # Retenção: só arquivos deste script, mantém os BACKUP_KEEP novos.
  local old
  # shellcheck disable=SC2012 # nomes gerados por este script (timestamp UTC)
  ls -1t "$BACKUP_DIR/$PREFIX"-*.tar.gz 2>/dev/null \
    | tail -n "+$((BACKUP_KEEP + 1))" \
    | while IFS= read -r old; do
        log "retenção: removendo $old"
        rm -f "$old" "$old.sha256"
      done || true
}

# Extrai e verifica num diretório temporário; imprime o caminho dele.
# Quem chama é dono de apagar.
extract_verified() { # arquivo
  local archive="$1" staging
  [[ -f "$archive" ]] || die "arquivo não encontrado: $archive"
  if [[ -f "$archive.sha256" ]]; then
    (cd "$(dirname "$archive")" \
      && sha256sum -c "$(basename "$archive").sha256" >/dev/null) \
      || die "checksum externo (.sha256) não confere: $archive"
  fi
  staging="$(mktemp -d)"
  tar -xzf "$archive" -C "$staging" \
    || { rm -rf "$staging"; die "não consegui extrair $archive"; }
  [[ -f "$staging/MANIFEST.txt" && -f "$staging/data/database.sqlite" ]] \
    || { rm -rf "$staging"; die "backup sem MANIFEST.txt ou sem banco"; }
  # Confere cada arquivo contra o manifesto (pega adulteração e
  # truncamento que o gzip sozinho não pegaria).
  if ! grep '^sha256 ' "$staging/MANIFEST.txt" | sed 's/^sha256 //' \
       | (cd "$staging" && sha256sum -c - >/dev/null 2>&1); then
    rm -rf "$staging"
    die "manifesto SHA-256 não confere; backup corrompido/adulterado"
  fi
  if ! sqlite_integrity "$staging/data/database.sqlite"; then
    rm -rf "$staging"
    die "banco do backup falhou no integrity_check"
  fi
  printf '%s\n' "$staging"
}

cmd_verify() {
  local staging
  staging="$(extract_verified "${1:-}")"
  rm -rf "$staging"
  log "backup íntegro: $1"
}

cmd_restore() {
  local archive="${1:-}" yes="${2:-}"
  [[ -n "$archive" ]] || die "uso: backup.sh restore <arquivo> --yes"
  [[ "$yes" == "--yes" ]] \
    || die "restore sobrescreve banco+uploads; confirme com --yes"
  # Dono não-root precisa ser numérico antes de tocar em qualquer
  # coisa (valor inválido no .env/ambiente não vira chown quebrado
  # depois do mv).
  [[ "$SDUI_UID" =~ ^[0-9]+$ && "$SDUI_GID" =~ ^[0-9]+$ ]] \
    || die "SDUI_UID/SDUI_GID inválidos ($SDUI_UID/$SDUI_GID); corrija no ambiente ou no .env"
  acquire_lock

  # Nunca restaurar por baixo do serviço rodando: o SQLite aberto
  # escreveria por cima do banco restaurado.
  if [[ "${BACKUP_SKIP_SERVICE_CHECK:-0}" != "1" ]] \
     && command -v docker >/dev/null 2>&1 \
     && [[ "$(docker inspect -f '{{.State.Running}}' "$CONTAINER_NAME" 2>/dev/null || true)" == "true" ]]; then
    die "container $CONTAINER_NAME está rodando; pare o serviço antes (docker compose stop) e tente de novo"
  fi

  local staging ts preserved
  staging="$(extract_verified "$archive")"
  # shellcheck disable=SC2064
  trap "rm -rf '$staging'" EXIT

  # Estado atual preservado ao lado, nunca apagado pelo restore.
  ts="$(date -u +%Y%m%dT%H%M%SZ)"
  preserved="$STATE_DIR/pre-restore-$ts"
  mkdir -p "$preserved"
  [[ -d "$DATA_DIR" ]] && mv "$DATA_DIR" "$preserved/data"
  [[ -d "$UPLOADS_DIR" ]] && mv "$UPLOADS_DIR" "$preserved/uploads"

  mkdir -p "$(dirname "$DATA_DIR")" "$(dirname "$UPLOADS_DIR")"
  mv "$staging/data" "$DATA_DIR"
  mv "$staging/uploads" "$UPLOADS_DIR"
  # Dono do processo não-root (etapa 9); sem root, avisa e segue.
  chown -R "$SDUI_UID:$SDUI_GID" "$DATA_DIR" "$UPLOADS_DIR" 2>/dev/null \
    || log "aviso: não consegui chown $SDUI_UID:$SDUI_GID em data/uploads (rode como root ou ajuste SDUI_UID/GID)"

  log "restore concluído de $archive"
  log "estado anterior preservado em $preserved (apague manualmente quando confirmar)"
  log "suba o serviço: docker compose up -d && curl -fsS http://127.0.0.1:\${PORT:-8080}/healthz"
}

cmd_list() {
  mkdir -p "$BACKUP_DIR"
  # shellcheck disable=SC2012 # nomes gerados por este script (timestamp UTC)
  ls -1t "$BACKUP_DIR/$PREFIX"-*.tar.gz 2>/dev/null \
    || log "nenhum backup em $BACKUP_DIR"
}

case "${1:-}" in
  create)  cmd_create ;;
  verify)  cmd_verify "${2:-}" ;;
  restore) cmd_restore "${2:-}" "${3:-}" ;;
  list)    cmd_list ;;
  *) echo "uso: $0 {create|verify <arquivo>|restore <arquivo> --yes|list}" >&2; exit 2 ;;
esac
