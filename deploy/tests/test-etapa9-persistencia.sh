#!/usr/bin/env bash
# Testes da etapa 9 (persistência/deploy): backup banco+uploads com
# verify/restore reais em diretório temporário + travas estáticas da
# imagem (não-root, healthcheck, binário compilado, .dockerignore) e
# da remoção do store morto/árvore duplicada.
#
# Uso: bash deploy/tests/test-etapa9-persistencia.sh
set -u

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMPROOT="$(mktemp -d)"
trap 'rm -rf "$TMPROOT"' EXIT

PASS=0; FAIL=0
ok()   { PASS=$((PASS + 1)); echo "ok - $1"; }
fail() { FAIL=$((FAIL + 1)); echo "FAIL - $1"; }
assert_contains() { # arquivo trecho descrição
  if grep -qF -- "$2" "$1" 2>/dev/null; then ok "$3"; else fail "$3 (não achei '$2' em $1)"; fi
}
assert_not_contains() {
  if grep -qF -- "$2" "$1" 2>/dev/null; then fail "$3 (achei '$2' em $1)"; else ok "$3"; fi
}
assert_absent() { [[ ! -e "$1" ]] && ok "$2" || fail "$2 ($1 existe)"; }
assert_present() { [[ -e "$1" ]] && ok "$2" || fail "$2 ($1 não existe)"; }

# --- Travas estáticas: imagem -------------------------------------------
D="$REPO_ROOT/server/Dockerfile"
assert_contains "$D" "dart build cli" "Dockerfile compila bundle AOT (dart build cli)"
# (o comentário do Dockerfile cita o comando; o que não pode é rodar)
if grep -qE '^[[:space:]]*(RUN|&&).*dart compile' "$D"; then
  fail "Dockerfile não usa dart compile exe (sem build hooks)"
else
  ok "Dockerfile não usa dart compile exe (sem build hooks)"
fi
assert_not_contains "$D" "dart run" "Dockerfile não usa dart run (JIT)"
assert_contains "$D" "/out/bundle/" "Dockerfile copia o bundle inteiro (bin+lib)"
assert_contains "$D" 'ENTRYPOINT ["/app/bin/server"]' "entrypoint é o binário do bundle"
assert_contains "$D" "ENV GIT_COMMIT_HASH=" "commit/build via ENV (build cli sem --define)"
assert_contains "$D" "USER 10001:10001" "imagem roda não-root"
assert_contains "$D" "HEALTHCHECK" "imagem tem HEALTHCHECK"
assert_contains "$D" '"--healthcheck"' "healthcheck usa o próprio binário"
assert_contains "$D" "debian:trixie-slim" "runtime slim sem SDK Dart (pin etapa 10)"
assert_not_contains "$D" "COPY . ." "Dockerfile não copia a árvore inteira"

DI="$REPO_ROOT/server/.dockerignore"
for pat in "data/" "uploads/" "scratch/" "*.exe" "*.sqlite" "*.onnx" "test/"; do
  assert_contains "$DI" "$pat" ".dockerignore barra $pat"
done

C="$REPO_ROOT/docker-compose.yml"
assert_contains "$C" 'user: "${SDUI_UID:-10001}:${SDUI_GID:-10001}"' "compose fixa usuário não-root"
assert_contains "$C" "DATABASE_PATH=/app/data/database.sqlite" "compose aponta DATABASE_PATH"
assert_not_contains "$C" "DATA_FILE" "compose sem DATA_FILE (store morto)"
assert_contains "$C" "read_only: true" "compose com raiz somente leitura"
assert_contains "$C" "healthcheck:" "compose declara healthcheck"
assert_contains "$C" '"/app/bin/server", "--healthcheck"' "healthcheck do compose usa binário do bundle"

# --- Store morto / árvore duplicada removidos ---------------------------
assert_absent "$REPO_ROOT/server/lib/src/store" "store JSON morto removido"
assert_absent "$REPO_ROOT/server/lib/src/repositories" "repositórios legados removidos"
assert_absent "$REPO_ROOT/server/database" "árvore database/ duplicada removida"
if grep -RInE "AcessiliaStore|src/store|database/migrations" \
     --exclude-dir=tests \
     "$REPO_ROOT/server/lib" "$REPO_ROOT/server/bin" "$REPO_ROOT/server/test" \
     "$REPO_ROOT/.github" "$REPO_ROOT/deploy" >/dev/null 2>&1; then
  fail "nenhuma referência ao store morto no código/CI/deploy"
else
  ok "nenhuma referência ao store morto no código/CI/deploy"
fi

# --- Backup: create/verify/restore reais --------------------------------
FIX="$TMPROOT/repo"
mkdir -p "$FIX/server/data/backups" "$FIX/server/data/piper-voices" \
         "$FIX/server/uploads/materials" "$FIX/server/uploads/.tmp" \
         "$TMPROOT/state"
python3 - "$FIX/server/data/database.sqlite" <<'PYEOF'
import sqlite3, sys
con = sqlite3.connect(sys.argv[1])
con.execute("PRAGMA journal_mode=WAL")
con.execute("CREATE TABLE t (v TEXT)")
con.execute("INSERT INTO t VALUES ('antes-do-backup')")
con.commit(); con.close()
PYEOF
echo "voz" > "$FIX/server/data/piper-voices/modelo.txt"
echo "backup-quente" > "$FIX/server/data/backups/nao-entra.sqlite"
echo "material-original" > "$FIX/server/uploads/materials/a.pdf"
echo "parcial" > "$FIX/server/uploads/.tmp/upload.part"

export REPO_DIR="$FIX" STATE_DIR="$TMPROOT/state" BACKUP_KEEP=2
export BACKUP_SKIP_SERVICE_CHECK=1
SDUI_UID="$(id -u)"; SDUI_GID="$(id -g)"; export SDUI_UID SDUI_GID
BACKUP_SH="$REPO_ROOT/deploy/backup.sh"

if bash "$BACKUP_SH" create >"$TMPROOT/create.log" 2>&1; then
  ok "backup create"
else
  fail "backup create"; cat "$TMPROOT/create.log"
fi
ARCHIVE="$(ls -1t "$TMPROOT/state/backups"/acessilia-backup-*.tar.gz 2>/dev/null | head -1)"
assert_present "$ARCHIVE" "arquivo de backup criado"
assert_present "$ARCHIVE.sha256" "checksum externo criado"
perm="$(stat -c '%a' "$ARCHIVE" 2>/dev/null || echo '?')"
[[ "$perm" == "600" ]] && ok "backup com permissão 600" || fail "backup com permissão 600 (atual: $perm)"

listing="$(tar -tzf "$ARCHIVE")"
grep -q "data/database.sqlite" <<<"$listing" && ok "backup contém o banco" || fail "backup contém o banco"
grep -q "uploads/materials/a.pdf" <<<"$listing" && ok "backup contém uploads" || fail "backup contém uploads"
grep -q "piper-voices/modelo.txt" <<<"$listing" && ok "backup contém restante de data/" || fail "backup contém restante de data/"
grep -q "nao-entra" <<<"$listing" && fail "backup exclui data/backups aninhado" || ok "backup exclui data/backups aninhado"
grep -q "upload.part" <<<"$listing" && fail "backup exclui uploads/.tmp" || ok "backup exclui uploads/.tmp"
grep -q "MANIFEST.txt" <<<"$listing" && ok "backup contém manifesto" || fail "backup contém manifesto"

bash "$BACKUP_SH" verify "$ARCHIVE" >/dev/null 2>&1 \
  && ok "verify de backup íntegro" || fail "verify de backup íntegro"

# Adultera um arquivo dentro do tar: manifesto tem que pegar.
mkdir -p "$TMPROOT/tamper" && tar -xzf "$ARCHIVE" -C "$TMPROOT/tamper"
echo "adulterado" > "$TMPROOT/tamper/uploads/materials/a.pdf"
tar -czf "$TMPROOT/adulterado.tar.gz" -C "$TMPROOT/tamper" MANIFEST.txt data uploads
if bash "$BACKUP_SH" verify "$TMPROOT/adulterado.tar.gz" >/dev/null 2>&1; then
  fail "verify rejeita backup adulterado"
else
  ok "verify rejeita backup adulterado"
fi

# Restore sem --yes recusa; com --yes volta ao estado do backup e
# preserva o estado atual ao lado.
python3 - "$FIX/server/data/database.sqlite" <<'PYEOF'
import sqlite3, sys
con = sqlite3.connect(sys.argv[1])
con.execute("UPDATE t SET v='depois-do-backup'"); con.commit(); con.close()
PYEOF
echo "material-novo" > "$FIX/server/uploads/materials/a.pdf"
echo "extra" > "$FIX/server/uploads/materials/extra.pdf"

if bash "$BACKUP_SH" restore "$ARCHIVE" >/dev/null 2>&1; then
  fail "restore sem --yes recusa"
else
  ok "restore sem --yes recusa"
fi

if bash "$BACKUP_SH" restore "$ARCHIVE" --yes >"$TMPROOT/restore.log" 2>&1; then
  ok "restore com --yes"
else
  fail "restore com --yes"; cat "$TMPROOT/restore.log"
fi
value="$(python3 -c "
import sqlite3
print(sqlite3.connect('$FIX/server/data/database.sqlite').execute('SELECT v FROM t').fetchone()[0])")"
[[ "$value" == "antes-do-backup" ]] && ok "banco restaurado ao estado do backup" \
  || fail "banco restaurado ao estado do backup (atual: $value)"
[[ "$(cat "$FIX/server/uploads/materials/a.pdf")" == "material-original" ]] \
  && ok "upload restaurado" || fail "upload restaurado"
assert_absent "$FIX/server/uploads/materials/extra.pdf" "arquivo pós-backup fora do restore"
ls -d "$TMPROOT/state"/pre-restore-* >/dev/null 2>&1 \
  && ok "estado anterior preservado em pre-restore-*" \
  || fail "estado anterior preservado em pre-restore-*"
grep -rq "material-novo" "$TMPROOT/state"/pre-restore-*/uploads/ \
  && ok "pre-restore guarda o estado que saiu" \
  || fail "pre-restore guarda o estado que saiu"

# Restore sem SDUI_UID/GID no ambiente lê o par do .env do repo
# (timer/manual não herdam o .env; sem isso o chown iria para 10001).
printf 'SDUI_UID=%s\nSDUI_GID=%s\n' "$(id -u)" "$(id -g)" > "$FIX/.env"
if (unset SDUI_UID SDUI_GID; bash "$BACKUP_SH" restore "$ARCHIVE" --yes) \
     >"$TMPROOT/restore-env.log" 2>&1; then
  ok "restore com uid/gid só no .env"
else
  fail "restore com uid/gid só no .env"; cat "$TMPROOT/restore-env.log"
fi
owner="$(stat -c '%u:%g' "$FIX/server/data" 2>/dev/null || echo '?')"
[[ "$owner" == "$(id -u):$(id -g)" ]] \
  && ok "restore devolve dono do .env ($owner)" \
  || fail "restore devolve dono do .env (atual: $owner)"
grep -q "não consegui chown" "$TMPROOT/restore-env.log" \
  && fail "restore via .env sem aviso de chown" \
  || ok "restore via .env sem aviso de chown"
rm -f "$FIX/.env"

# UID inválido recusa antes de tocar nos dados.
if SDUI_UID=abc bash "$BACKUP_SH" restore "$ARCHIVE" --yes >/dev/null 2>&1; then
  fail "restore com SDUI_UID inválido recusa"
else
  ok "restore com SDUI_UID inválido recusa"
fi
[[ "$(cat "$FIX/server/uploads/materials/a.pdf")" == "material-original" ]] \
  && ok "dados intactos após restore recusado" \
  || fail "dados intactos após restore recusado"

# Retenção: BACKUP_KEEP=2, cria mais dois (timestamps distintos).
sleep 1; bash "$BACKUP_SH" create >/dev/null 2>&1
sleep 1; bash "$BACKUP_SH" create >/dev/null 2>&1
count="$(ls -1 "$TMPROOT/state/backups"/acessilia-backup-*.tar.gz | wc -l)"
[[ "$count" == "2" ]] && ok "retenção mantém BACKUP_KEEP=2" \
  || fail "retenção mantém BACKUP_KEEP=2 (atual: $count)"

# Units do agendamento existem e apontam para o script.
assert_contains "$REPO_ROOT/deploy/acessilia-backup.timer" "OnCalendar=" "timer diário de backup"
assert_contains "$REPO_ROOT/deploy/acessilia-backup.service" "backup.sh create" "service roda backup create"

echo
echo "etapa9: $PASS ok, $FAIL falhas"
[[ "$FAIL" == "0" ]]
