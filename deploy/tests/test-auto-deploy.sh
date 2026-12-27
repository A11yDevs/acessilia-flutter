#!/usr/bin/env bash
# Testes simulados do deploy/auto-deploy.sh: git real (origin bare local),
# docker e curl substituídos por stubs controlados por arquivos em
# $STUB_DIR. Nenhum acesso à rede, nenhum Docker real, nenhuma produção.
#
# Uso: bash deploy/tests/test-auto-deploy.sh   (KEEP_TMP=1 mantém os tmp)
set -u

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMPROOT="$(mktemp -d)"
if [[ "${KEEP_TMP:-0}" != "1" ]]; then
  trap 'rm -rf "$TMPROOT"' EXIT
else
  echo "TMPROOT=$TMPROOT"
fi

PASS=0
FAIL=0
FAILED_TESTS=()

ok()   { PASS=$((PASS + 1)); echo "ok - $1"; }
fail() { FAIL=$((FAIL + 1)); FAILED_TESTS+=("$1"); echo "FAIL - $1"; }

assert_eq() { # esperado atual descrição
  if [[ "$1" == "$2" ]]; then ok "$3"; else fail "$3 (esperado='$1' atual='$2')"; fi
}
assert_contains() { # arquivo trecho descrição
  if [[ -f "$1" ]] && grep -qF -- "$2" "$1"; then ok "$3"; else fail "$3 (não achei '$2' em $1)"; fi
}
assert_not_contains() {
  if [[ -f "$1" ]] && grep -qF -- "$2" "$1"; then fail "$3 (achei '$2' em $1)"; else ok "$3"; fi
}
assert_file_exists() {
  if [[ -e "$1" ]]; then ok "$2"; else fail "$2 (não existe: $1)"; fi
}

# ---------------------------------------------------------------------------
# Stubs
# ---------------------------------------------------------------------------
STUB_BIN="$TMPROOT/stub-bin"
mkdir -p "$STUB_BIN"

cat > "$STUB_BIN/curl" <<'STUB'
#!/usr/bin/env bash
# Stub de curl: distingue GitHub API (check-runs) de /health pela URL.
set -u
printf '%s\n' "$*" >> "$STUB_DIR/curl-argv.log"
outfile="" writeout="" url="" prev=""
for arg in "$@"; do
  case "$prev" in
    -o) outfile="$arg" ;;
    -w) writeout="$arg" ;;
    -K) cat >> "$STUB_DIR/curl-stdin.log" ;;
  esac
  prev="$arg"
  url="$arg"
done

if [[ "$url" == *"/check-runs"* ]]; then
  count=0
  [[ -f "$STUB_DIR/api_calls" ]] && count="$(cat "$STUB_DIR/api_calls")"
  echo $((count + 1)) > "$STUB_DIR/api_calls"
  page=1
  page_re='[?&]page=([0-9]+)'
  [[ "$url" =~ $page_re ]] && page="${BASH_REMATCH[1]}"
  body_file="$STUB_DIR/api_body"
  [[ -f "$STUB_DIR/api_body_page$page" ]] && body_file="$STUB_DIR/api_body_page$page"
  code=200
  [[ -f "$STUB_DIR/api_code" ]] && code="$(cat "$STUB_DIR/api_code")"
  if [[ -n "$outfile" ]]; then
    cat "$body_file" > "$outfile" 2>/dev/null || echo '{}' > "$outfile"
  else
    cat "$body_file" 2>/dev/null || echo '{}'
  fi
  if [[ -n "$writeout" ]]; then
    printf '%s' "${writeout//\%\{http_code\}/$code}"
  fi
  exit 0
fi

if [[ "$url" == *"/health" ]]; then
  result="ok"
  if [[ -f "$STUB_DIR/health_seq" ]]; then
    idx=0
    [[ -f "$STUB_DIR/health_idx" ]] && idx="$(cat "$STUB_DIR/health_idx")"
    result="$(sed -n "$((idx + 1))p" "$STUB_DIR/health_seq")"
    [[ -z "$result" ]] && result="ok"
    echo $((idx + 1)) > "$STUB_DIR/health_idx"
  fi
  if [[ "$result" == "ok" ]]; then
    echo '{"status":"ok"}'
    exit 0
  fi
  exit 22
fi

exit 0
STUB

cat > "$STUB_BIN/docker" <<'STUB'
#!/usr/bin/env bash
# Stub de docker: estado em arquivos $STUB_DIR/*, chamadas em docker.log.
set -u
printf '%s\n' "$*" >> "$STUB_DIR/docker.log"
get() { cat "$STUB_DIR/$1" 2>/dev/null || echo "${2:-}"; }

case "${1:-}" in
  inspect)
    [[ "$(get container_exists 1)" == "1" ]] || exit 1
    fmt=""
    [[ "${2:-}" == "-f" ]] && fmt="${3:-}"
    case "$fmt" in
      *State.Running*) [[ "$(get container_running 1)" == "1" ]] && echo true || echo false ;;
      "{{.Image}}") get prev_image_id "prev-image-id" ;;
      "{{.Config.Image}}") get prev_image_name "acessilia-flutter-sdui-server:latest" ;;
      *) echo '{}' ;;
    esac
    ;;
  compose)
    case "${2:-}" in
      build)
        rc="$(get build_exit 0)"
        [[ "$rc" == "0" ]] && echo "new-image-id" > "$STUB_DIR/current_image_id"
        exit "$rc"
        ;;
      up)
        rc="$(get up_exit 0)"
        if [[ "$rc" == "0" ]]; then
          echo 1 > "$STUB_DIR/container_exists"
          echo 1 > "$STUB_DIR/container_running"
        fi
        exit "$rc"
        ;;
      stop) echo 0 > "$STUB_DIR/container_running" ;;
      start) echo 1 > "$STUB_DIR/container_running" ;;
      config) get compose_image "acessilia-flutter-sdui-server:latest" ;;
    esac
    ;;
  image)
    case "${2:-}" in
      inspect) get current_image_id "$(get prev_image_id prev-image-id)" ;;
      prune) ;;
    esac
    ;;
  tag) exit "$(get tag_exit 0)" ;;
  cp)
    mode="$(get cp_mode ok)"
    dest="${@: -1}"
    case "$mode" in
      absent) echo "Error: No such container:path" >&2; exit 1 ;;
      fail) echo "boom" >&2; exit 1 ;;
      *)
        mkdir -p "$dest"
        if [[ -n "${STUB_UPLOADS_SRC:-}" && -d "$STUB_UPLOADS_SRC" ]]; then
          cp -a "$STUB_UPLOADS_SRC/." "$dest/"
        fi
        ;;
    esac
    ;;
  exec) get uploads_probe "EXISTS" ;;
esac
exit 0
STUB
chmod +x "$STUB_BIN/curl" "$STUB_BIN/docker"

# ---------------------------------------------------------------------------
# Cenário base: seed (commit A) -> origin bare -> clone REPO_DIR, marcador=A
# ---------------------------------------------------------------------------
SCEN="" SEED="" REPO="" STATE="" STUB_DIR="" SHA_A="" SHA_B="" RC=0

new_scenario() {
  SCEN="$TMPROOT/$1"
  SEED="$SCEN/seed" REPO="$SCEN/repo" STATE="$SCEN/state" STUB_DIR="$SCEN/stub"
  mkdir -p "$SEED/deploy" "$SEED/server/data" "$SEED/server/uploads" "$SEED/docs" "$STATE" "$STUB_DIR"
  cp "$REPO_ROOT/deploy/auto-deploy.sh" "$SEED/deploy/auto-deploy.sh"
  echo 'services: {}' > "$SEED/docker-compose.yml"
  echo "v1" > "$SEED/server/code.txt"
  touch "$SEED/server/data/.gitkeep" "$SEED/server/uploads/.gitkeep"
  echo "guia" > "$SEED/docs/guide.md"
  git -C "$SEED" init -q -b main
  git -C "$SEED" config user.email test@example.invalid
  git -C "$SEED" config user.name "Deploy Test"
  git -C "$SEED" add -A
  git -C "$SEED" commit -qm "commit A"
  SHA_A="$(git -C "$SEED" rev-parse HEAD)"
  git clone -q --bare "$SEED" "$SCEN/origin.git"
  git -C "$SEED" remote add origin "$SCEN/origin.git"
  git clone -q "$SCEN/origin.git" "$REPO"
  printf '%s\n' "$SHA_A" > "$STATE/last-deployed"
  echo 1 > "$STUB_DIR/container_exists"
  echo 1 > "$STUB_DIR/container_running"
  echo "prev-image-id" > "$STUB_DIR/prev_image_id"
  echo "acessilia-flutter-sdui-server:latest" > "$STUB_DIR/prev_image_name"
  SHA_B=""
}

# Commit B no seed (arquivo e conteúdo passados), push para o origin.
commit_b() { # caminho conteudo [data-iso]
  local path="$1" content="$2" date="${3:-}"
  mkdir -p "$SEED/$(dirname "$path")"
  printf '%s\n' "$content" > "$SEED/$path"
  git -C "$SEED" add -A
  if [[ -n "$date" ]]; then
    GIT_AUTHOR_DATE="$date" GIT_COMMITTER_DATE="$date" \
      git -C "$SEED" commit -qm "commit B"
  else
    git -C "$SEED" commit -qm "commit B"
  fi
  git -C "$SEED" push -q origin main
  SHA_B="$(git -C "$SEED" rev-parse HEAD)"
}

# Fixture de check-runs da GitHub API.
write_api() { # modo
  python3 - "$1" "$STUB_DIR/api_body" <<'PYEOF'
import json, sys
mode, path = sys.argv[1], sys.argv[2]
required = ["Server Analyze & Test", "Flutter Analyze & Test",
            "Deploy Tests",
            "Analyze (actions)", "Analyze (c-cpp)",
            "Analyze (java-kotlin)", "Analyze (swift)"]
runs = []
next_id = [100]
def add(name, status="completed", conclusion="success"):
    next_id[0] += 1
    runs.append({"id": next_id[0], "name": name, "status": status,
                 "conclusion": conclusion,
                 "app": {"slug": "github-actions"}})
if mode == "green":
    for n in required: add(n)
elif mode == "pending":
    for n in required[:-1]: add(n)
    add(required[-1], status="in_progress", conclusion=None)
elif mode == "failed":
    for n in required[:-1]: add(n)
    add(required[-1], conclusion="failure")
elif mode == "skipped":
    for n in required[:-1]: add(n)
    add(required[-1], conclusion="skipped")
elif mode == "missing_one":
    for n in required[:-1]: add(n)
elif mode == "none":
    pass
elif mode == "duplicate_latest_green":
    add(required[0], conclusion="failure")   # tentativa antiga falhou
    for n in required: add(n)                # re-run verde (id maior)
elif mode == "duplicate_latest_red":
    for n in required: add(n)
    add(required[0], conclusion="failure")   # re-run mais novo falhou
elif mode == "other_failed_green":
    for n in required: add(n)
    add("Build Release macOS", conclusion="failure")
else:
    raise SystemExit(f"modo desconhecido: {mode}")
json.dump({"total_count": len(runs), "check_runs": runs}, open(path, "w"))
PYEOF
  echo 200 > "$STUB_DIR/api_code"
}

run_deploy() { # [VAR=valor ...]
  env -i PATH="$STUB_BIN:/usr/local/bin:/usr/bin:/bin" HOME="$SCEN" \
    TMPDIR="${TMPDIR:-/tmp}" \
    REPO_DIR="$REPO" STATE_DIR="$STATE" LOCK_FILE="$SCEN/deploy.lock" \
    GITHUB_REPO="A11yDevs/acessilia-flutter" \
    GITHUB_API_URL="https://api.github.test" \
    HEALTH_ATTEMPTS=3 HEALTH_INTERVAL_SEC=0 PORT=18080 \
    STUB_DIR="$STUB_DIR" "$@" \
    bash "$REPO/deploy/auto-deploy.sh" > "$SCEN/out.log" 2> "$SCEN/err.log"
  RC=$?
  cat "$SCEN/out.log" "$SCEN/err.log" > "$SCEN/all.log"
}

marker() { cat "$STATE/last-deployed" 2>/dev/null || echo "<nenhum>"; }
docker_calls() {
  local n=0
  if [[ -f "$STUB_DIR/docker.log" ]]; then
    n="$(grep -cF -- "$1" "$STUB_DIR/docker.log" || true)"
  fi
  echo "${n:-0}"
}

# ---------------------------------------------------------------------------
echo "== gate de CI =="

new_scenario green; commit_b server/code.txt v2; write_api green; run_deploy
assert_eq 0 "$RC" "CI verde: exit 0"
assert_eq "$SHA_B" "$(marker)" "CI verde: marcador avança"
assert_eq 1 "$(docker_calls 'compose build')" "CI verde: build rodou"
assert_eq 1 "$(docker_calls 'compose up')" "CI verde: up rodou"
assert_contains "$STUB_DIR/docker.log" "tag new-image-id acessilia-rfw-server:last-healthy" "CI verde: imagem nova etiquetada last-healthy"
assert_contains "$STUB_DIR/docker.log" "tag prev-image-id acessilia-rfw-server:rollback" "CI verde: imagem anterior guardada p/ rollback"
# Etapa 9: bind mounts passam ao uid/gid do processo não-root (só
# verificável rodando como root, como o systemd em produção).
if [[ "$(id -u)" == "0" ]]; then
  assert_eq "10001:10001" "$(stat -c '%u:%g' "$REPO/server/data")" "CI verde: server/data pertence ao usuário não-root"
  assert_eq "10001:10001" "$(stat -c '%u:%g' "$REPO/server/uploads")" "CI verde: server/uploads pertence ao usuário não-root"
fi

new_scenario pending; commit_b server/code.txt v2; write_api pending; run_deploy
assert_eq 0 "$RC" "CI pendente: exit 0 (aguardando)"
assert_eq "$SHA_A" "$(marker)" "CI pendente: marcador não avança"
assert_eq 0 "$(docker_calls 'compose build')" "CI pendente: sem build"
assert_eq "$SHA_A" "$(git -C "$REPO" rev-parse HEAD)" "CI pendente: árvore nem deu pull"

new_scenario failed; commit_b server/code.txt v2; write_api failed; run_deploy
assert_eq 1 "$RC" "CI vermelho: exit 1"
assert_eq "$SHA_A" "$(marker)" "CI vermelho: marcador não avança"
assert_eq 0 "$(docker_calls 'compose build')" "CI vermelho: sem build/up"

new_scenario skipped; commit_b server/code.txt v2; write_api skipped; run_deploy
assert_eq 1 "$RC" "check obrigatório skipped: exit 1 (não é verde)"
assert_eq "$SHA_A" "$(marker)" "check skipped: marcador não avança"

new_scenario missing; commit_b server/code.txt v2; write_api missing_one; run_deploy
assert_eq 0 "$RC" "check ausente (recente): exit 0 aguardando"
assert_eq "$SHA_A" "$(marker)" "check ausente: marcador não avança"
assert_eq 0 "$(docker_calls 'compose build')" "check ausente: sem build"

new_scenario no_checks_code; commit_b server/code.txt v2; write_api none; run_deploy
assert_eq 0 "$RC" "sem checks + código (recente): aguardando"
assert_eq "$SHA_A" "$(marker)" "sem checks + código: marcador não avança"

new_scenario no_checks_stale; commit_b server/code.txt v2 "2020-01-01T00:00:00Z"; write_api none; run_deploy
assert_eq 1 "$RC" "sem checks há muito tempo: exit 1 (alerta)"
assert_eq "$SHA_A" "$(marker)" "sem checks stale: marcador não avança"

new_scenario docs_only; commit_b docs/guide.md "guia v2"; write_api none; run_deploy
assert_eq 0 "$RC" "só docs sem checks: deploy liberado"
assert_eq "$SHA_B" "$(marker)" "só docs sem checks: marcador avança"
assert_contains "$SCEN/all.log" "só documentação" "só docs: exceção registrada no log"

new_scenario docs_only_disabled; commit_b docs/guide.md "guia v2"; write_api none
run_deploy ALLOW_DOCS_ONLY_NO_CHECKS=0
assert_eq "$SHA_A" "$(marker)" "só docs com exceção desligada: não implanta"

new_scenario dup_green; commit_b server/code.txt v2; write_api duplicate_latest_green; run_deploy
assert_eq "$SHA_B" "$(marker)" "re-run: falha antiga + verde novo implanta"

new_scenario dup_red; commit_b server/code.txt v2; write_api duplicate_latest_red; run_deploy
assert_eq 1 "$RC" "re-run: verde antigo + falha nova bloqueia"
assert_eq "$SHA_A" "$(marker)" "re-run vermelho: marcador não avança"

new_scenario other_failed; commit_b server/code.txt v2; write_api other_failed_green; run_deploy
assert_eq "$SHA_B" "$(marker)" "build macOS falho (não obrigatório) não bloqueia servidor"
assert_contains "$SCEN/all.log" "não obrigatório falhou" "falha não obrigatória registrada como aviso"

new_scenario api_500; commit_b server/code.txt v2; write_api green
echo 500 > "$STUB_DIR/api_code"; run_deploy
assert_eq 1 "$RC" "API 500: exit 1 fail-closed"
assert_eq "$SHA_A" "$(marker)" "API 500: marcador não avança"

new_scenario api_rate; commit_b server/code.txt v2
echo '{"message":"API rate limit exceeded for 127.0.0.1."}' > "$STUB_DIR/api_body"
echo 403 > "$STUB_DIR/api_code"; run_deploy
assert_eq 0 "$RC" "API rate limit: exit 0 aguardando"
assert_eq "$SHA_A" "$(marker)" "API rate limit: marcador não avança"

new_scenario api_invalid; commit_b server/code.txt v2
echo 'isto nao e json' > "$STUB_DIR/api_body"; echo 200 > "$STUB_DIR/api_code"; run_deploy
assert_eq 1 "$RC" "API JSON inválido: exit 1 fail-closed"
assert_eq "$SHA_A" "$(marker)" "API JSON inválido: marcador não avança"

new_scenario pagination; commit_b server/code.txt v2
python3 - "$STUB_DIR" <<'PYEOF'
import json, sys
d = sys.argv[1]
required = ["Server Analyze & Test", "Flutter Analyze & Test",
            "Deploy Tests",
            "Analyze (actions)", "Analyze (c-cpp)",
            "Analyze (java-kotlin)", "Analyze (swift)"]
def run(i, name):
    return {"id": i, "name": name, "status": "completed",
            "conclusion": "success", "app": {"slug": "github-actions"}}
page1 = [run(100 + i, n) for i, n in enumerate(required)]
# total = obrigatorios + Coverage Report (pagina 2): forca a paginacao.
json.dump({"total_count": len(required) + 1, "check_runs": page1},
          open(f"{d}/api_body_page1", "w"))
json.dump({"total_count": len(required) + 1,
           "check_runs": [run(200, "Coverage Report")]},
          open(f"{d}/api_body_page2", "w"))
PYEOF
echo 200 > "$STUB_DIR/api_code"; run_deploy
assert_eq "$SHA_B" "$(marker)" "paginação da API: implanta com checks completos"
# 2 páginas x 2 execuções do gate (antes do pull e após o reexec do script)
assert_eq 4 "$(cat "$STUB_DIR/api_calls")" "paginação da API: buscou a página 2"

new_scenario token; commit_b server/code.txt v2; write_api green
run_deploy GITHUB_TOKEN="tok_secret-123"
assert_eq "$SHA_B" "$(marker)" "com token: implanta"
assert_contains "$STUB_DIR/curl-stdin.log" "Authorization: Bearer tok_secret-123" "token vai via stdin do curl"
assert_not_contains "$STUB_DIR/curl-argv.log" "tok_secret-123" "token NÃO aparece em argv"
assert_not_contains "$SCEN/all.log" "tok_secret-123" "token NÃO aparece no log"

new_scenario break_glass; commit_b server/code.txt v2; write_api failed
run_deploy DEPLOY_CI_GATE=off
assert_eq "$SHA_B" "$(marker)" "break-glass DEPLOY_CI_GATE=off implanta sem CI"
assert_contains "$SCEN/all.log" "break-glass" "break-glass registrado como ALERTA"
if [[ -f "$STUB_DIR/api_calls" ]]; then fail "break-glass não chama a API"; else ok "break-glass não chama a API"; fi

new_scenario already; commit_b server/code.txt v2; write_api green
printf '%s\n' "$SHA_B" > "$STATE/last-deployed"; run_deploy
assert_eq 0 "$RC" "já implantado: exit 0"
if [[ -f "$STUB_DIR/api_calls" ]]; then fail "já implantado: sem chamada de API"; else ok "já implantado: sem chamada de API"; fi
assert_eq 0 "$(docker_calls 'compose')" "já implantado: sem docker compose"

new_scenario jq_green; commit_b server/code.txt v2; write_api green
run_deploy CI_JSON_PARSER=jq
assert_eq "$SHA_B" "$(marker)" "parser jq: CI verde implanta"

new_scenario jq_failed; commit_b server/code.txt v2; write_api failed
run_deploy CI_JSON_PARSER=jq
assert_eq 1 "$RC" "parser jq: CI vermelho bloqueia"
assert_eq "$SHA_A" "$(marker)" "parser jq vermelho: marcador não avança"

new_scenario empty_required; commit_b server/code.txt v2; write_api green
run_deploy REQUIRED_CHECKS=" , "
assert_eq 1 "$RC" "REQUIRED_CHECKS vazio: fail-closed"
assert_eq "$SHA_A" "$(marker)" "REQUIRED_CHECKS vazio: marcador não avança"

new_scenario bad_parser; commit_b server/code.txt v2; write_api green
run_deploy CI_JSON_PARSER=bogus
assert_eq 1 "$RC" "parser inválido: fail-closed"
assert_eq "$SHA_A" "$(marker)" "parser inválido: marcador não avança"

# ---------------------------------------------------------------------------
echo "== build / health / rollback / quarentena =="

new_scenario build_fail; commit_b server/code.txt v2; write_api green
echo 1 > "$STUB_DIR/build_exit"; run_deploy
assert_eq 1 "$RC" "build falhou: exit 1"
assert_eq "$SHA_A" "$(marker)" "build falhou: marcador não avança"
assert_eq 0 "$(docker_calls 'compose up')" "build falhou: sem up (antigo intacto)"
assert_eq 0 "$(docker_calls 'compose stop')" "build falhou: sem stop (antigo intacto)"
echo 0 > "$STUB_DIR/build_exit"; run_deploy
assert_eq 0 "$RC" "build falhou: quarentena segura a retentativa imediata"
assert_eq 1 "$(docker_calls 'compose build')" "quarentena: não rebuilda a cada ciclo"
# Expira a quarentena e tenta de novo: agora implanta.
awk '{print $1, 1, $3}' "$STATE/last-failed" > "$STATE/last-failed.tmp" \
  && mv "$STATE/last-failed.tmp" "$STATE/last-failed"
run_deploy
assert_eq "$SHA_B" "$(marker)" "quarentena expirada: retenta e implanta"

new_scenario health_rollback; commit_b server/code.txt v2; write_api green
mkdir -p "$SCEN/container-uploads"
echo "do-container" > "$SCEN/container-uploads/container.txt"
echo "keep" > "$REPO/server/uploads/keep.txt"
echo '{"db":1}' > "$REPO/server/data/acessilia_db.json"
printf 'fail\nfail\nfail\nok\n' > "$STUB_DIR/health_seq"
run_deploy STUB_UPLOADS_SRC="$SCEN/container-uploads"
assert_eq 1 "$RC" "health falhou: exit 1"
assert_eq "$SHA_A" "$(marker)" "health falhou: marcador não avança"
assert_contains "$STUB_DIR/docker.log" "tag prev-image-id acessilia-flutter-sdui-server:latest" "rollback reetiqueta imagem anterior"
assert_eq 2 "$(docker_calls 'compose up')" "rollback sobe a versão anterior (2º up)"
assert_contains "$SCEN/all.log" "Rollback concluído" "rollback saudável registrado"
assert_file_exists "$REPO/server/uploads/keep.txt" "uploads do host preservados no rollback"
assert_file_exists "$REPO/server/uploads/container.txt" "uploads do container migrados e preservados"
assert_contains "$REPO/server/data/acessilia_db.json" '"db":1' "dados preservados no rollback"
if ls "$STATE"/backups/data-* >/dev/null 2>&1; then ok "snapshot de server/data criado"; else fail "snapshot de server/data criado"; fi
assert_file_exists "$STATE/last-failed" "quarentena registrada após health falho"
builds_before="$(docker_calls 'compose build')"
run_deploy
assert_eq 0 "$RC" "health falhou: próximo ciclo não flapa produção"
assert_eq "$builds_before" "$(docker_calls 'compose build')" "quarentena: sem novo build/up no ciclo seguinte"
awk '{print $1, 1, $3}' "$STATE/last-failed" > "$STATE/last-failed.tmp" \
  && mv "$STATE/last-failed.tmp" "$STATE/last-failed"
rm -f "$STUB_DIR/health_seq" "$STUB_DIR/health_idx"
run_deploy
assert_eq "$SHA_B" "$(marker)" "quarentena expirada + health ok: implanta"

new_scenario rollback_unhealthy; commit_b server/code.txt v2; write_api green
printf 'fail\nfail\nfail\nfail\nfail\nfail\n' > "$STUB_DIR/health_seq"; run_deploy
assert_eq 1 "$RC" "rollback também sem health: exit 1"
assert_eq "$SHA_A" "$(marker)" "rollback sem health: marcador não avança"
assert_contains "$SCEN/all.log" "Intervenção manual" "rollback sem health pede intervenção manual"

new_scenario first_deploy_health_fail; commit_b server/code.txt v2; write_api green
echo 0 > "$STUB_DIR/container_exists"; echo 0 > "$STUB_DIR/container_running"
printf 'fail\nfail\nfail\n' > "$STUB_DIR/health_seq"; run_deploy
assert_eq 1 "$RC" "primeiro deploy sem health: exit 1"
assert_eq "$SHA_A" "$(marker)" "primeiro deploy sem health: marcador não avança"
assert_contains "$SCEN/all.log" "sem imagem anterior para rollback" "sem rollback possível é dito explicitamente"

new_scenario first_deploy_ok; commit_b server/code.txt v2; write_api green
echo 0 > "$STUB_DIR/container_exists"; echo 0 > "$STUB_DIR/container_running"
run_deploy
assert_eq 0 "$RC" "primeiro deploy com health ok: exit 0"
assert_eq "$SHA_B" "$(marker)" "primeiro deploy: marcador avança"

new_scenario migrate_fail; commit_b server/code.txt v2; write_api green
echo fail > "$STUB_DIR/cp_mode"; run_deploy
assert_eq 1 "$RC" "migração de uploads falhou: exit 1"
assert_eq "$SHA_A" "$(marker)" "migração falhou: marcador não avança"
assert_eq 0 "$(docker_calls 'compose up')" "migração falhou: sem up (sem recriar)"
assert_eq 1 "$(docker_calls 'compose start')" "migração falhou: serviço antigo religado"

new_scenario reexec; write_api green
printf '\n# v2 do script\n' >> "$SEED/deploy/auto-deploy.sh"
commit_b server/code.txt v2; run_deploy
assert_eq 0 "$RC" "script atualizado no pull: reexecuta e implanta"
assert_eq "$SHA_B" "$(marker)" "reexec: marcador avança uma vez"
assert_eq 2 "$(cat "$STUB_DIR/api_calls")" "reexec: gate roda na versão antiga e na nova"

# ---------------------------------------------------------------------------
echo "== ruleset proposto =="

python3 - "$REPO_ROOT" <<'PYEOF' && ok "ruleset JSON: contextos exatos CI+CodeQL, sem builds push-only" || fail "ruleset JSON: contextos exatos CI+CodeQL"
import json, sys
root = sys.argv[1]
rs = json.load(open(f"{root}/deploy/github-ruleset-main.json"))
assert rs["target"] == "branch" and rs["enforcement"] == "active"
assert rs["conditions"]["ref_name"]["include"] == ["refs/heads/main"]
types = [r["type"] for r in rs["rules"]]
assert "deletion" in types and "non_fast_forward" in types and "pull_request" in types
checks = next(r for r in rs["rules"] if r["type"] == "required_status_checks")
contexts = [c["context"] for c in checks["parameters"]["required_status_checks"]]
expected = ["Server Analyze & Test", "Flutter Analyze & Test",
            "Deploy Tests",
            "Analyze (actions)", "Analyze (c-cpp)",
            "Analyze (java-kotlin)", "Analyze (swift)"]
assert contexts == expected, contexts
assert all(c.get("integration_id") == 15368
           for c in checks["parameters"]["required_status_checks"])
# Cada contexto é um job real dos workflows (guarda contra drift de nome).
workflows = open(f"{root}/.github/workflows/ci.yml").read() + \
            open(f"{root}/.github/workflows/codeql.yml").read()
for ctx in contexts:
    assert f"name: {ctx}" in workflows, ctx
PYEOF

# Dry-run do apply não toca na rede (curl stub registraria a chamada).
new_scenario ruleset_dryrun
env -i PATH="$STUB_BIN:/usr/local/bin:/usr/bin:/bin" HOME="$SCEN" STUB_DIR="$STUB_DIR" \
  bash "$REPO_ROOT/deploy/apply-github-ruleset.sh" --dry-run > "$SCEN/dry.log" 2>&1
assert_eq 0 "$?" "apply-ruleset --dry-run: exit 0"
assert_contains "$SCEN/dry.log" "Server Analyze & Test" "dry-run imprime os checks"
assert_contains "$SCEN/dry.log" "nada foi aplicado" "dry-run deixa claro que não aplicou"
if [[ -f "$STUB_DIR/curl-argv.log" ]]; then fail "dry-run sem rede"; else ok "dry-run sem rede"; fi

env -i PATH="$STUB_BIN:/usr/local/bin:/usr/bin:/bin" HOME="$SCEN" STUB_DIR="$STUB_DIR" \
  bash "$REPO_ROOT/deploy/apply-github-ruleset.sh" --apply > "$SCEN/apply.log" 2>&1
if [[ $? -ne 0 ]]; then ok "--apply sem --yes é recusado"; else fail "--apply sem --yes é recusado"; fi
if [[ -f "$STUB_DIR/curl-argv.log" ]]; then fail "--apply sem --yes sem rede"; else ok "--apply sem --yes sem rede"; fi

bash -n "$REPO_ROOT/deploy/auto-deploy.sh" && ok "bash -n auto-deploy.sh" || fail "bash -n auto-deploy.sh"
bash -n "$REPO_ROOT/deploy/apply-github-ruleset.sh" && ok "bash -n apply-github-ruleset.sh" || fail "bash -n apply-github-ruleset.sh"
if command -v shellcheck >/dev/null 2>&1; then
  # -S warning: info (SC2012/SC2015) e ruido conhecido dos testes;
  # warning+ (ex. SC2155, mascara retorno) reprova. No CI o
  # A ferramenta e instalada de proposito no CI (deploy-tests);
  # o skip abaixo so vale local, sem ela instalada.
  shellcheck -S warning "$REPO_ROOT"/deploy/*.sh "$REPO_ROOT"/deploy/tests/*.sh \
    && ok "shellcheck limpo (warning+)" || fail "shellcheck limpo (warning+)"
else
  echo "skip - shellcheck não instalado"
fi

echo
echo "Resultado: $PASS ok, $FAIL falhas"
if [[ "$FAIL" -gt 0 ]]; then
  printf 'FALHOU: %s\n' "${FAILED_TESTS[@]}"
  exit 1
fi
