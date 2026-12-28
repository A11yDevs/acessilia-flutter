#!/usr/bin/env bash
set -euo pipefail

# Pull-based auto-deploy for Acessilia RFW Server (timer systemd, 2 min).
#
# Gate de CI (fail-closed): um SHA novo de origin/main só é implantado se
# todos os checks obrigatórios (REQUIRED_CHECKS) estiverem concluídos com
# sucesso na GitHub API (check-runs do SHA). Check pendente/ausente, API
# fora do ar, rate limit ou resposta inválida => NÃO implanta, NÃO avança
# o marcador e tenta de novo no próximo ciclo. O gate roda ANTES do pull,
# então nem a árvore de trabalho avança para um SHA sem CI verde.
#
# Rollback: antes do build, a imagem do container atual é etiquetada como
# acessilia-rfw-server:rollback. Se o /health do novo container falhar, a
# imagem anterior volta a ser a imagem do serviço (com o docker-compose.yml
# do commit anterior saudável, quando conhecido) e o /health é reverificado.
# Uploads (server/uploads) e dados (server/data) são bind mounts no host e
# nunca são apagados; um snapshot de server/data é guardado antes do `up`
# para recuperação manual (nunca restaurado automaticamente, para não
# perder escritas feitas durante a janela do deploy que falhou).
#
# Quarentena anti-flap: um SHA cujo build ou health falhou não é tentado de
# novo a cada 2 minutos (isso derrubaria a produção em loop no caso do
# health). Ele fica em quarentena por DEPLOY_RETRY_COOLDOWN_SEC (health) /
# BUILD_RETRY_COOLDOWN_SEC (build), até um commit novo chegar ou o arquivo
# $STATE_DIR/last-failed ser removido manualmente.
#
# Códigos de saída: 0 = implantado, já estava implantado, aguardando CI
# (pendente/ausente/rate limit) ou SHA em quarentena; 1 = check obrigatório
# falhou, erro de API/parser, build/health/rollback falhou ou CI ausente
# há tempo demais (GATE_STALE_SEC). O timer continua rodando nos dois casos.
#
# Token GitHub (opcional): o repositório é público e a API de check-runs
# funciona sem token, mas o limite anônimo é 60 req/h por IP (o timer usa
# ~30/h com 1 página). Defina GITHUB_TOKEN (ou GH_TOKEN /
# DEPLOY_GITHUB_TOKEN) no .env do servidor — somente leitura basta — para
# subir o limite. O token vai para o curl via stdin (-K -), nunca em argv
# (visível em `ps`) nem nos logs.
#
# Break-glass: DEPLOY_CI_GATE=off no .env do servidor desliga o gate (ex.:
# GitHub API fora do ar e correção urgente). É registrado como ALERTA no
# log a cada execução. Não defina isso no repositório.
#
# Requisito do gate: python3 ou jq no servidor para interpretar o JSON da
# API. Sem nenhum dos dois o gate falha fechado (não implanta).

REPO_DIR="${REPO_DIR:-/opt/acessilia-flutter}"
BRANCH="${BRANCH:-main}"
LOCK_FILE="${LOCK_FILE:-/tmp/acessilia-flutter-deploy.lock}"
LOG_PREFIX="[acessilia-flutter-deploy]"

log() { echo "$LOG_PREFIX $*"; }
alert() { echo "$LOG_PREFIX ALERTA: $*" >&2; }

exec 9>"$LOCK_FILE"
if ! flock -n 9; then
  log "Outra execução já está em andamento. Saindo."
  exit 0
fi

cd "$REPO_DIR"

# Carrega variáveis de ambiente (ex.: PORT, GITHUB_TOKEN) se existir .env.
# Valores do .env do servidor vencem os do ambiente do systemd para as
# variáveis que ele define.
if [[ -f ".env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source ".env"
  set +a
fi

PORT="${PORT:-8080}"
STATE_DIR="${STATE_DIR:-/var/lib/acessilia-flutter}"
STATE_FILE="${STATE_FILE:-$STATE_DIR/last-deployed}"
FAILED_FILE="${FAILED_FILE:-$STATE_DIR/last-failed}"
CONTAINER_NAME="${CONTAINER_NAME:-acessilia-rfw-server}"
SERVICE="${SERVICE:-sdui-server}"
ROLLBACK_TAG="${ROLLBACK_TAG:-acessilia-rfw-server:rollback}"
LAST_HEALTHY_TAG="${LAST_HEALTHY_TAG:-acessilia-rfw-server:last-healthy}"

DEPLOY_CI_GATE="${DEPLOY_CI_GATE:-on}"
GITHUB_API_URL="${GITHUB_API_URL:-https://api.github.com}"
GITHUB_REPO="${GITHUB_REPO:-}"
GITHUB_TOKEN="${GITHUB_TOKEN:-${GH_TOKEN:-${DEPLOY_GITHUB_TOKEN:-}}}"
# Não exportar o token para subprocessos (docker compose etc.).
export -n GITHUB_TOKEN GH_TOKEN DEPLOY_GITHUB_TOKEN 2>/dev/null || true
# Checks obrigatórios: mesmos contextos do ruleset proposto para a main
# (deploy/github-ruleset-main.json). Os jobs Build Release */Create GitHub
# Release/Generate Version NÃO entram: só rodam em push na main (nunca em
# PR) e uma falha de build macOS/APK não deve bloquear correção do
# servidor. Coverage Report também fica fora (redundante com os testes e
# depende de upload/download de artefatos).
REQUIRED_CHECKS="${REQUIRED_CHECKS:-Server Analyze & Test,Flutter Analyze & Test,Deploy Tests,Analyze (actions),Analyze (c-cpp),Analyze (java-kotlin),Analyze (swift)}"
# Push só de documentação não gera check nenhum (paths-ignore nos dois
# workflows). Sem esta exceção, um commit de docs na ponta da main travaria
# todos os deploys seguintes. A exceção só vale se o diff inteiro for
# docs/** ou *.md e nenhum check obrigatório presente tiver falhado.
ALLOW_DOCS_ONLY_NO_CHECKS="${ALLOW_DOCS_ONLY_NO_CHECKS:-1}"
GATE_STALE_SEC="${GATE_STALE_SEC:-7200}"
DEPLOY_RETRY_COOLDOWN_SEC="${DEPLOY_RETRY_COOLDOWN_SEC:-3600}"
BUILD_RETRY_COOLDOWN_SEC="${BUILD_RETRY_COOLDOWN_SEC:-900}"
HEALTH_ATTEMPTS="${HEALTH_ATTEMPTS:-30}"
HEALTH_INTERVAL_SEC="${HEALTH_INTERVAL_SEC:-1}"
CI_JSON_PARSER="${CI_JSON_PARSER:-auto}"
DATA_BACKUP_KEEP="${DATA_BACKUP_KEEP:-3}"
# Etapa 9: a imagem roda como não-root; os bind mounts precisam
# pertencer a esse uid/gid (arquivos da imagem antiga são do root).
SDUI_UID="${SDUI_UID:-10001}"
SDUI_GID="${SDUI_GID:-10001}"

mkdir -p "$STATE_DIR" server/data server/uploads
# Backup agendado (etapa 9) é instalado manualmente uma vez; avisa em
# todo deploy enquanto o timer não existir no servidor.
if [[ ! -f /etc/systemd/system/acessilia-backup.timer ]]; then
  alert "timer de backup não instalado (/etc/systemd/system/acessilia-backup.timer); ver deploy/README.md (backup agendado)."
fi
LAST_DEPLOYED="$(cat "$STATE_FILE" 2>/dev/null || true)"

# ---------------------------------------------------------------------------
# Utilidades
# ---------------------------------------------------------------------------

health_check() {
  local attempt
  for attempt in $(seq 1 "$HEALTH_ATTEMPTS"); do
    if curl -fsS --max-time 5 "http://127.0.0.1:${PORT}/health" >/dev/null 2>&1; then
      return 0
    fi
    if [[ "$attempt" -lt "$HEALTH_ATTEMPTS" && "$HEALTH_INTERVAL_SEC" != "0" ]]; then
      sleep "$HEALTH_INTERVAL_SEC"
    fi
  done
  return 1
}

# Registra SHA que falhou (build/health/snapshot) para a quarentena.
record_failure() {
  local sha="$1" reason="$2"
  printf '%s %s %s\n' "$sha" "$(date +%s)" "$reason" > "$FAILED_FILE.tmp" \
    && mv "$FAILED_FILE.tmp" "$FAILED_FILE" \
    || alert "não consegui gravar $FAILED_FILE; o SHA pode ser retentado no próximo ciclo."
}

# Retorna 0 se o SHA está em quarentena (não tentar agora).
quarantine_active() {
  local sha="$1" failed_sha failed_ts failed_reason cooldown now age
  [[ -f "$FAILED_FILE" ]] || return 1
  read -r failed_sha failed_ts failed_reason < "$FAILED_FILE" || return 1
  [[ "$failed_sha" == "$sha" ]] || return 1
  case "${failed_reason:-}" in
    build|migrate|snapshot|stop) cooldown="$BUILD_RETRY_COOLDOWN_SEC" ;;
    *) cooldown="$DEPLOY_RETRY_COOLDOWN_SEC" ;;
  esac
  [[ "$cooldown" -gt 0 ]] || return 1
  now="$(date +%s)"
  age=$((now - ${failed_ts:-0}))
  if [[ "$age" -lt "$cooldown" ]]; then
    log "SHA $sha falhou antes (${failed_reason:-?} há ${age}s) e está em quarentena por mais $((cooldown - age))s. Remova $FAILED_FILE para forçar nova tentativa."
    return 0
  fi
  return 1
}

clear_failure() {
  local sha="$1" failed_sha
  [[ -f "$FAILED_FILE" ]] || return 0
  read -r failed_sha _ < "$FAILED_FILE" || return 0
  if [[ "$failed_sha" == "$sha" ]]; then
    rm -f "$FAILED_FILE"
  fi
}

# ---------------------------------------------------------------------------
# Gate de CI via GitHub API (check-runs do SHA)
# ---------------------------------------------------------------------------

# Descobre owner/repo a partir da URL do origin (https ou ssh).
github_repo_slug() {
  if [[ -n "$GITHUB_REPO" ]]; then
    printf '%s\n' "$GITHUB_REPO"
    return 0
  fi
  local url
  url="$(git remote get-url origin 2>/dev/null || true)"
  if [[ "$url" =~ github\.com[:/]([^/]+/[^/]+)$ ]]; then
    local slug="${BASH_REMATCH[1]}"
    slug="${slug%.git}"
    printf '%s\n' "$slug"
    return 0
  fi
  return 1
}

# Interpreta as páginas JSON de check-runs e imprime, em linhas:
#   TOTAL <n>            check-runs do app github-actions coletados
#   TOTAL_COUNT <n>      total_count informado pela API (1ª página)
#   CHECK <nome>\t<status|MISSING>\t<conclusion|->
#   OTHER_FAILED <nome>\t<conclusion>   (checks não obrigatórios falhos)
# Para nomes repetidos (re-runs, PR + push no mesmo SHA) vale o de maior id.
parse_check_runs() {
  local parser="$CI_JSON_PARSER"
  if [[ "$parser" == "auto" ]]; then
    if command -v python3 >/dev/null 2>&1; then
      parser="python3"
    elif command -v jq >/dev/null 2>&1; then
      parser="jq"
    else
      alert "nem python3 nem jq encontrados; gate de CI não consegue interpretar a API (instale um dos dois). Não implantando."
      return 1
    fi
  fi

  case "$parser" in
    python3)
      REQUIRED_CHECKS="$REQUIRED_CHECKS" python3 - "$@" <<'PYEOF'
import json, os, sys

required = [c.strip() for c in os.environ["REQUIRED_CHECKS"].split(",") if c.strip()]
runs = []
total_count = None
for path in sys.argv[1:]:
    with open(path, encoding="utf-8") as fh:
        data = json.load(fh)
    if total_count is None:
        total_count = data.get("total_count")
    for run in data.get("check_runs") or []:
        app = run.get("app") or {}
        if app.get("slug") not in (None, "github-actions"):
            continue
        runs.append(run)

latest = {}
for run in runs:
    name = run.get("name")
    if name is None:
        continue
    if name not in latest or (run.get("id") or 0) > (latest[name].get("id") or 0):
        latest[name] = run

print(f"TOTAL {len(runs)}")
print(f"TOTAL_COUNT {total_count if total_count is not None else len(runs)}")
for name in required:
    run = latest.get(name)
    if run is None:
        print(f"CHECK {name}\tMISSING\t-")
    else:
        print(f"CHECK {name}\t{run.get('status') or '-'}\t{run.get('conclusion') or '-'}")
for name, run in sorted(latest.items()):
    if name in required:
        continue
    if run.get("status") == "completed" and run.get("conclusion") != "success":
        print(f"OTHER_FAILED {name}\t{run.get('conclusion') or '-'}")
PYEOF
      ;;
    jq)
      jq -s -r --arg req "$REQUIRED_CHECKS" '
        ($req | split(",") | map(gsub("^ +| +$"; "")) | map(select(length > 0))) as $required
        | ([.[].check_runs[]? | select(.app == null or .app.slug == "github-actions")]) as $runs
        | (if length > 0 then .[0].total_count else null end) as $total_count
        | ($runs | sort_by(.name) | group_by(.name) | map(max_by(.id))) as $latest
        | "TOTAL \($runs | length)",
          "TOTAL_COUNT \($total_count // ($runs | length))",
          ($required[] as $r
            | (($latest[] | select(.name == $r)) // null)
            | if . == null then "CHECK \($r)\tMISSING\t-"
              else "CHECK \($r)\t\(.status // "-")\t\(.conclusion // "-")" end),
          ($latest[]
            | select(.name as $n | ($required | index($n)) == null)
            | select(.status == "completed" and .conclusion != "success")
            | "OTHER_FAILED \(.name)\t\(.conclusion // "-")")
      ' "$@"
      ;;
    *)
      alert "CI_JSON_PARSER='$parser' inválido (use auto, python3 ou jq). Não implantando."
      return 1
      ;;
  esac
}

# O diff entre o último implantado (ou o pai do SHA) e o SHA é só docs?
diff_is_docs_only() {
  local sha="$1" base="" files f
  # Sem deploy anterior não há base confiável: o código abaixo do commit de
  # docs nunca foi implantado nem testado, então a exceção não vale.
  if [[ -n "$LAST_DEPLOYED" ]] && git cat-file -e "${LAST_DEPLOYED}^{commit}" 2>/dev/null; then
    base="$LAST_DEPLOYED"
  else
    return 1
  fi
  files="$(git diff --name-only "$base" "$sha" 2>/dev/null)" || return 1
  # Diff vazio = nenhum código mudou; trata como docs-only.
  [[ -z "$files" ]] && return 0
  while IFS= read -r f; do
    case "$f" in
      docs/*|*.md) ;;
      *) return 1 ;;
    esac
  done <<< "$files"
  return 0
}

# Retorna: 0 = pode implantar; 10 = aguardar (pendente/ausente/rate limit);
# 11 = check obrigatório falhou; 12 = erro (API/parser/configuração).
ci_gate_inner() {
  local sha="$1"

  if [[ "$DEPLOY_CI_GATE" == "off" ]]; then
    alert "DEPLOY_CI_GATE=off (break-glass): implantando $sha SEM verificar o CI."
    return 0
  fi

  if [[ -z "${REQUIRED_CHECKS//[ ,]/}" ]]; then
    alert "REQUIRED_CHECKS vazio; gate mal configurado. Não implantando $sha."
    return 12
  fi

  local slug
  if ! slug="$(github_repo_slug)"; then
    alert "não consegui descobrir owner/repo do origin; defina GITHUB_REPO no .env. Não implantando $sha."
    return 12
  fi

  if [[ -n "$GITHUB_TOKEN" && ! "$GITHUB_TOKEN" =~ ^[A-Za-z0-9_.-]+$ ]]; then
    alert "GITHUB_TOKEN com caracteres inesperados; recusando usá-lo. Não implantando $sha."
    return 12
  fi

  local tmpdir="$GATE_TMPDIR" page=1 total=0 total_count=0 parsed=""

  while [[ "$page" -le 10 ]]; do
    local body="$tmpdir/page-$page.json" http_code url
    url="${GITHUB_API_URL%/}/repos/${slug}/commits/${sha}/check-runs?per_page=100&page=${page}"
    local -a curl_args=(-sS --max-time 20
      -H "Accept: application/vnd.github+json"
      -H "X-GitHub-Api-Version: 2022-11-28"
      -o "$body" -w '%{http_code}')
    if [[ -n "$GITHUB_TOKEN" ]]; then
      # Token via stdin (-K -): não aparece em argv/`ps` nem no log.
      http_code="$(printf 'header = "Authorization: Bearer %s"\n' "$GITHUB_TOKEN" \
        | curl -K - "${curl_args[@]}" "$url")" || http_code="000"
    else
      http_code="$(curl "${curl_args[@]}" "$url")" || http_code="000"
    fi

    case "$http_code" in
      200) ;;
      403|429)
        if grep -qi "rate limit" "$body" 2>/dev/null; then
          log "GitHub API com rate limit ao consultar checks de $sha; aguardando próximo ciclo (defina GITHUB_TOKEN no .env para elevar o limite)."
          return 10
        fi
        alert "GitHub API respondeu HTTP $http_code ao consultar checks de $sha. Não implantando."
        return 12
        ;;
      *)
        alert "GitHub API respondeu HTTP $http_code ao consultar checks de $sha. Não implantando."
        return 12
        ;;
    esac

    if ! parsed="$(parse_check_runs "$tmpdir"/page-*.json)"; then
      alert "resposta da GitHub API para $sha não pôde ser interpretada. Não implantando."
      return 12
    fi
    total="$(printf '%s\n' "$parsed" | awk '/^TOTAL /{print $2}')"
    total_count="$(printf '%s\n' "$parsed" | awk '/^TOTAL_COUNT /{print $2}')"
    if [[ "${total:-0}" -ge "${total_count:-0}" ]]; then
      break
    fi
    page=$((page + 1))
  done

  local pass=0 pending=0 failed=0 missing=0 required_total=0
  local line name status conclusion
  while IFS= read -r line; do
    case "$line" in
      CHECK\ *)
        required_total=$((required_total + 1))
        IFS=$'\t' read -r name status conclusion <<< "${line#CHECK }"
        if [[ "$status" == "MISSING" ]]; then
          missing=$((missing + 1))
          log "check obrigatório ausente para $sha: $name"
        elif [[ "$status" != "completed" ]]; then
          pending=$((pending + 1))
          log "check obrigatório pendente para $sha: $name ($status)"
        elif [[ "$conclusion" == "success" ]]; then
          pass=$((pass + 1))
        else
          failed=$((failed + 1))
          alert "check obrigatório falhou para $sha: $name ($conclusion)"
        fi
        ;;
      OTHER_FAILED\ *)
        IFS=$'\t' read -r name conclusion <<< "${line#OTHER_FAILED }"
        log "aviso: check não obrigatório falhou para $sha: $name ($conclusion); não bloqueia o deploy."
        ;;
    esac
  done <<< "$parsed"

  if [[ "$failed" -gt 0 ]]; then
    alert "CI vermelho para $sha ($failed check(s) obrigatório(s) falho(s)). Não implantando; marcador não avança."
    return 11
  fi

  if [[ "$pass" -eq "$required_total" && "$required_total" -gt 0 ]]; then
    log "CI verde para $sha ($pass/$required_total checks obrigatórios). Liberado para deploy."
    return 0
  fi

  # Pendente/ausente: exceção para push só de documentação (sem checks por
  # paths-ignore), desde que nada presente tenha falhado (acima) nem esteja
  # pendente.
  if [[ "$ALLOW_DOCS_ONLY_NO_CHECKS" == "1" && "$pending" -eq 0 ]] \
     && diff_is_docs_only "$sha"; then
    log "SHA $sha sem todos os checks, mas o diff é só documentação (docs/**, *.md); liberando deploy sem CI (ALLOW_DOCS_ONLY_NO_CHECKS=1)."
    return 0
  fi

  # CI ausente/pendente há muito tempo é problema (workflow desativado,
  # paths-ignore inesperado): sinaliza com erro em vez de esperar calado.
  local commit_ts now age
  commit_ts="$(git show -s --format=%ct "$sha" 2>/dev/null || echo 0)"
  now="$(date +%s)"
  age=$((now - commit_ts))
  if [[ "$commit_ts" -gt 0 && "$age" -gt "$GATE_STALE_SEC" ]]; then
    alert "checks obrigatórios de $sha incompletos há ${age}s (pendentes=$pending ausentes=$missing, total de check-runs=${total:-0}). Não implantando; verifique se o CI rodou para esse SHA."
    return 12
  fi

  log "CI de $sha ainda incompleto (ok=$pass pendentes=$pending ausentes=$missing). Aguardando próximo ciclo; marcador não avança."
  return 10
}

# Wrapper: roda o gate em subshell só para limpar o tmpdir via trap EXIT
# sem vazar trap RETURN para o resto do script.
ci_gate() {
  local tmpdir
  tmpdir="$(mktemp -d)"
  (
    # shellcheck disable=SC2064
    trap "rm -rf '$tmpdir'" EXIT
    GATE_TMPDIR="$tmpdir" ci_gate_inner "$@"
  )
}

# ---------------------------------------------------------------------------
# Migração de uploads (comportamento anterior, preservado)
# ---------------------------------------------------------------------------
# docker-compose.yml monta ./server/uploads em /app/uploads. Antes do `up`,
# os uploads do container atual são copiados para server/uploads/ (o
# container parado é a fonte da verdade, então a cópia sobrescreve qualquer
# arquivo parcial de uma tentativa anterior). Na primeira vez isso migra os
# arquivos que viviam só na camada gravável do container antigo; depois é
# no-op (mesmo diretório nos dois lados). Se a cópia falhar, o deploy aborta
# sem recriar o container.
migrate_uploads() {
  docker inspect "$CONTAINER_NAME" >/dev/null 2>&1 || return 0

  # Container rodando: distingue "sem /app/uploads" (nada a migrar, nem
  # para o serviço) de falha do docker exec (aborta sem parar/recriar).
  if [[ "$(docker inspect -f '{{.State.Running}}' "$CONTAINER_NAME" 2>/dev/null)" == "true" ]]; then
    local probe
    probe="$(docker exec "$CONTAINER_NAME" sh -c 'test -d /app/uploads && echo EXISTS || echo ABSENT' 2>/dev/null || true)"
    case "$probe" in
      ABSENT)
        log "Container sem /app/uploads; nada a migrar."
        return 0
        ;;
      EXISTS) ;;
      *)
        alert "não consegui verificar /app/uploads no container; abortando sem recriar."
        return 1
        ;;
    esac
  fi

  local staging
  staging="$(mktemp -d "$REPO_DIR/.uploads-migration.XXXXXX")"

  if ! docker compose stop "$SERVICE" >/dev/null; then
    rm -rf "$staging"
    alert "não consegui parar o $SERVICE; abortando sem recriar."
    return 1
  fi

  if docker cp "$CONTAINER_NAME:/app/uploads/." "$staging/" 2>"$staging.err"; then
    if cp -a "$staging/." server/uploads/; then
      rm -rf "$staging" "$staging.err"
      log "Uploads do container mesclados em server/uploads/."
      return 0
    fi
    alert "falha ao mesclar uploads em server/uploads/."
  elif grep -qiE "no such|could not find" "$staging.err"; then
    # Container parado e sem /app/uploads: nada a migrar; o up sobe o serviço.
    rm -rf "$staging" "$staging.err"
    log "Container sem /app/uploads; nada a migrar."
    return 0
  else
    cat "$staging.err" >&2
    alert "falha ao copiar uploads do container."
  fi

  rm -rf "$staging" "$staging.err"
  docker compose start "$SERVICE" >/dev/null 2>&1 || true
  alert "deploy abortado sem recriar o container; nova tentativa no próximo ciclo."
  return 1
}

# Snapshot de server/data (bind mount) antes do `up`, com o container
# parado. Serve para recuperação manual se a versão nova corromper os
# dados; nunca é restaurado automaticamente (não perder escritas novas).
snapshot_data() {
  local sha="$1"
  [[ -d server/data ]] || return 0
  local backups="$STATE_DIR/backups"
  mkdir -p "$backups" || return 1
  local dest
  dest="$backups/data-${sha:0:12}-$(date +%Y%m%dT%H%M%S)"
  if ! cp -a server/data "$dest.tmp"; then
    rm -rf "$dest.tmp"
    return 1
  fi
  mv "$dest.tmp" "$dest" || return 1
  log "Snapshot de server/data guardado em $dest."
  # Retenção: mantém os DATA_BACKUP_KEEP mais recentes.
  local old
  ls -1dt "$backups"/data-* 2>/dev/null | tail -n "+$((DATA_BACKUP_KEEP + 1))" \
    | while IFS= read -r old; do rm -rf "$old"; done || true
  return 0
}

# Etapa 9 (não-root): garante que data/uploads pertencem ao uid/gid
# do processo no container. Roda com o serviço parado, depois da
# migração de uploads (que copia como root). Rollback para a imagem
# antiga (root) continua funcionando com arquivos de outro dono.
# Falha de chown não aborta: o healthcheck + rollback protegem, e o
# alerta fica no journal.
fix_bind_mount_permissions() {
  if [[ ! "$SDUI_UID" =~ ^[0-9]+$ || ! "$SDUI_GID" =~ ^[0-9]+$ ]]; then
    alert "SDUI_UID/SDUI_GID inválidos ($SDUI_UID/$SDUI_GID); pulando chown dos bind mounts."
    return 0
  fi
  mkdir -p server/data server/uploads
  if chown -R "$SDUI_UID:$SDUI_GID" server/data server/uploads 2>/dev/null; then
    log "Bind mounts server/data e server/uploads ajustados para $SDUI_UID:$SDUI_GID (processo não-root)."
  else
    alert "não consegui chown $SDUI_UID:$SDUI_GID em server/data e server/uploads; o container não-root pode não conseguir escrever."
  fi
}

# Volta para a imagem anterior saudável. Usa o docker-compose.yml do commit
# anterior (se conhecido) para não misturar imagem antiga com compose novo,
# e restaura a branch ao final para o próximo ciclo poder dar pull.
# Uploads/dados (bind mounts) não são tocados.
rollback() {
  local prev_image_id="$1" prev_image_name="$2" prev_commit="$3" failed_sha="$4"

  log "Rollback: voltando para a imagem anterior ($prev_image_id)..."
  if ! docker tag "$prev_image_id" "$prev_image_name"; then
    alert "rollback falhou ao etiquetar a imagem anterior como $prev_image_name."
    return 1
  fi

  local checked_out=0
  if [[ -n "$prev_commit" && "$prev_commit" != "$failed_sha" ]] \
     && git cat-file -e "${prev_commit}^{commit}" 2>/dev/null; then
    if git checkout --quiet --detach "$prev_commit" 2>/dev/null; then
      checked_out=1
    else
      alert "rollback: não consegui checkout do commit anterior $prev_commit (árvore suja?); subindo imagem anterior com o compose atual."
    fi
  fi

  local up_ok=1
  docker compose up -d --no-build --remove-orphans || up_ok=0

  local health_ok=0
  if [[ "$up_ok" == "1" ]] && health_check; then
    health_ok=1
  fi

  if [[ "$checked_out" == "1" ]]; then
    if ! git checkout --quiet "$BRANCH" 2>/dev/null; then
      alert "rollback: não consegui voltar para a branch $BRANCH; o próximo ciclo tenta corrigir (árvore limpa) ou aborta."
    fi
  fi

  if [[ "$health_ok" == "1" ]]; then
    log "Rollback concluído: versão anterior saudável no ar. Commit que falhou: $failed_sha (marcador continua em ${LAST_DEPLOYED:-<nenhum>})."
    return 0
  fi
  alert "rollback subiu a imagem anterior, mas o /health não respondeu. Intervenção manual necessária."
  return 1
}

# ---------------------------------------------------------------------------
# Fluxo principal
# ---------------------------------------------------------------------------

git fetch origin "$BRANCH" --quiet
REMOTE_HASH="$(git rev-parse "origin/$BRANCH")"

# Só considera "já implantado" o último commit que passou no gate, no build
# E no health. Se algo falhar, o marcador não avança.
if [[ "$LAST_DEPLOYED" == "$REMOTE_HASH" ]]; then
  exit 0
fi

if quarantine_active "$REMOTE_HASH"; then
  exit 0
fi

log "Novo commit detectado (${LAST_DEPLOYED:-<nenhum>} -> $REMOTE_HASH). Verificando CI..."

gate_rc=0
ci_gate "$REMOTE_HASH" || gate_rc=$?
case "$gate_rc" in
  0) ;;
  10) exit 0 ;;  # aguardando CI/rate limit: próximo ciclo tenta de novo
  *) exit 1 ;;   # CI vermelho ou erro: visível no journal, sem implantar
esac

# Garante estar na branch de deploy com árvore limpa (um rollback
# interrompido pode ter deixado HEAD detached). Árvore suja = não mexe.
current_branch="$(git symbolic-ref --short -q HEAD || true)"
if [[ "$current_branch" != "$BRANCH" ]]; then
  if [[ -z "$(git status --porcelain --untracked-files=no)" ]]; then
    log "HEAD fora da branch $BRANCH (${current_branch:-detached}); voltando para $BRANCH."
    git checkout --quiet "$BRANCH"
  else
    alert "HEAD fora da branch $BRANCH e árvore com alterações locais; abortando sem mexer."
    exit 1
  fi
fi

# Garante fast-forward limpo sem merge acidental
git checkout -- deploy/auto-deploy.sh 2>/dev/null || true
git pull --ff-only origin "$BRANCH"

# Se o pull trocou este script, reexecuta a versão nova do início, para
# nunca misturar metade do script antigo com metade do novo. O flock no
# fd 9 sobrevive ao exec, então a trava continua valendo. O gate roda de
# novo na versão nova (a lista de checks dela é a que vale).
if [[ -z "${ACESSILIA_DEPLOY_REEXEC:-}" ]]; then
  export ACESSILIA_DEPLOY_REEXEC=1
  exec /bin/bash "$REPO_DIR/deploy/auto-deploy.sh" "$@"
fi

# Captura a imagem atual ANTES do build: é o alvo do rollback. Se existe
# container mas não dá para identificar a imagem dele, não implanta sem
# caminho de volta.
PREV_IMAGE_ID=""
PREV_IMAGE_NAME=""
if docker inspect "$CONTAINER_NAME" >/dev/null 2>&1; then
  PREV_IMAGE_ID="$(docker inspect -f '{{.Image}}' "$CONTAINER_NAME" 2>/dev/null || true)"
  PREV_IMAGE_NAME="$(docker inspect -f '{{.Config.Image}}' "$CONTAINER_NAME" 2>/dev/null || true)"
  if [[ -z "$PREV_IMAGE_ID" || -z "$PREV_IMAGE_NAME" ]]; then
    alert "container $CONTAINER_NAME existe, mas não consegui identificar a imagem atual; abortando sem implantar (sem rollback confiável)."
    exit 1
  fi
  if ! docker tag "$PREV_IMAGE_ID" "$ROLLBACK_TAG"; then
    alert "não consegui etiquetar a imagem atual como $ROLLBACK_TAG; abortando sem implantar."
    exit 1
  fi
  log "Imagem atual guardada para rollback: $PREV_IMAGE_ID ($ROLLBACK_TAG)."
fi

# Captura commit hash e build time para injetar no build (health endpoint)
GIT_COMMIT_HASH="$(git rev-parse --short HEAD)"
export GIT_COMMIT_HASH
BUILD_TIME="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
export BUILD_TIME

# Constrói a nova imagem ANTES de reiniciar o container atual. Se o build
# falhar, a versão antiga continua no ar intocada.
log "Construindo nova imagem Docker (commit: $GIT_COMMIT_HASH, build: $BUILD_TIME)..."
if ! docker compose build "$SERVICE"; then
  alert "build da imagem do commit $REMOTE_HASH falhou; versão atual continua no ar. Marcador não avança."
  record_failure "$REMOTE_HASH" build
  exit 1
fi

# Nome/id da imagem nova (para etiquetar last-healthy após o health).
NEW_IMAGE_NAME="$PREV_IMAGE_NAME"
if [[ -z "$NEW_IMAGE_NAME" ]]; then
  NEW_IMAGE_NAME="$(docker compose config --images 2>/dev/null | head -n 1 || true)"
fi
NEW_IMAGE_ID=""
if [[ -n "$NEW_IMAGE_NAME" ]]; then
  NEW_IMAGE_ID="$(docker image inspect -f '{{.Id}}' "$NEW_IMAGE_NAME" 2>/dev/null || true)"
fi

if ! migrate_uploads; then
  record_failure "$REMOTE_HASH" migrate
  exit 1
fi

# Para o serviço (se ainda estiver rodando) para snapshot consistente e
# troca de container sem aceitar escrita na versão que está saindo.
if [[ "$(docker inspect -f '{{.State.Running}}' "$CONTAINER_NAME" 2>/dev/null || true)" == "true" ]]; then
  if ! docker compose stop "$SERVICE" >/dev/null; then
    alert "não consegui parar o $SERVICE antes do up; abortando sem recriar."
    record_failure "$REMOTE_HASH" stop
    exit 1
  fi
fi

fix_bind_mount_permissions

if ! snapshot_data "$REMOTE_HASH"; then
  alert "snapshot de server/data falhou; abortando sem recriar o container."
  docker compose start "$SERVICE" >/dev/null 2>&1 || true
  record_failure "$REMOTE_HASH" snapshot
  exit 1
fi

# Sobe/reconcilia os serviços e remove containers órfãos (ex.: Caddy antigo).
# O Apache do host continua sendo o único ponto de entrada externo.
# --no-build: usa exatamente a imagem construída acima (ou, no rollback, a
# imagem anterior reetiquetada), sem rebuild surpresa.
log "Reiniciando serviço $SERVICE na porta $PORT..."
if ! docker compose up -d --no-build --remove-orphans; then
  alert "docker compose up falhou para o commit $REMOTE_HASH."
  record_failure "$REMOTE_HASH" health
  if [[ -n "$PREV_IMAGE_ID" ]]; then
    rollback "$PREV_IMAGE_ID" "$PREV_IMAGE_NAME" "$LAST_DEPLOYED" "$REMOTE_HASH" || true
  fi
  exit 1
fi

# Verifica saúde do serviço após subir
if health_check; then
  printf '%s\n' "$REMOTE_HASH" > "$STATE_FILE.tmp"
  mv "$STATE_FILE.tmp" "$STATE_FILE"
  clear_failure "$REMOTE_HASH"
  if [[ -n "$NEW_IMAGE_ID" ]]; then
    docker tag "$NEW_IMAGE_ID" "$LAST_HEALTHY_TAG" \
      || alert "não consegui etiquetar a imagem nova como $LAST_HEALTHY_TAG (deploy OK mesmo assim)."
  fi
  log "Deploy concluído com sucesso! Commit ativo: $REMOTE_HASH"
else
  alert "/health não respondeu após o deploy do commit $REMOTE_HASH."
  record_failure "$REMOTE_HASH" health
  if [[ -n "$PREV_IMAGE_ID" ]]; then
    rollback "$PREV_IMAGE_ID" "$PREV_IMAGE_NAME" "$LAST_DEPLOYED" "$REMOTE_HASH" || true
  else
    alert "sem imagem anterior para rollback (primeiro deploy?); container novo deixado como está para diagnóstico. Marcador não avança."
  fi
  exit 1
fi

# Só imagens dangling; as etiquetas rollback/last-healthy preservam as duas
# últimas imagens saudáveis contra o prune.
docker image prune -f >/dev/null 2>&1 || true
