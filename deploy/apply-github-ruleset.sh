#!/usr/bin/env bash
set -euo pipefail

# Proposta de ruleset para proteger a branch main (ver
# deploy/github-ruleset-main.json e a seção correspondente do
# deploy/README.md). Este script NÃO é chamado pelo auto-deploy nem pelo
# timer; é uma ferramenta manual do mantenedor.
#
# Sem argumentos (ou com --dry-run): apenas valida e imprime o payload,
# sem tocar na rede. Para aplicar de verdade é preciso passar
# explicitamente --apply --yes e ter GITHUB_TOKEN com permissão de
# administração do repositório (fine-grained: Administration = read/write;
# classic: escopo repo). Se já existir um ruleset com o mesmo nome, ele é
# atualizado (PUT); senão, criado (POST).
#
# ANTES de aplicar, leia os pré-requisitos no deploy/README.md — em
# especial: o paths-ignore de pull_request do codeql.yml faz PR só de
# documentação nunca reportar os checks "Analyze (...)", o que travaria o
# merge desses PRs com este ruleset ativo.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PAYLOAD_FILE="${PAYLOAD_FILE:-$SCRIPT_DIR/github-ruleset-main.json}"
GITHUB_API_URL="${GITHUB_API_URL:-https://api.github.com}"
GITHUB_REPO="${GITHUB_REPO:-A11yDevs/acessilia-flutter}"
GITHUB_TOKEN="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
export -n GITHUB_TOKEN GH_TOKEN 2>/dev/null || true

MODE="dry-run"
CONFIRMED=0
for arg in "$@"; do
  case "$arg" in
    --dry-run) MODE="dry-run" ;;
    --apply) MODE="apply" ;;
    --yes) CONFIRMED=1 ;;
    *)
      echo "Uso: $0 [--dry-run | --apply --yes]" >&2
      exit 2
      ;;
  esac
done

if [[ ! -f "$PAYLOAD_FILE" ]]; then
  echo "Payload não encontrado: $PAYLOAD_FILE" >&2
  exit 1
fi

# Valida o JSON e extrai o nome do ruleset (python3 ou jq).
ruleset_name() {
  if command -v python3 >/dev/null 2>&1; then
    python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["name"])' "$PAYLOAD_FILE"
  elif command -v jq >/dev/null 2>&1; then
    jq -r '.name' "$PAYLOAD_FILE"
  else
    echo "Instale python3 ou jq para validar o payload." >&2
    return 1
  fi
}

NAME="$(ruleset_name)"

if [[ "$MODE" == "dry-run" ]]; then
  echo "DRY-RUN: nenhum acesso à rede, nada foi aplicado."
  echo "Repositório alvo: $GITHUB_REPO"
  echo "Ruleset: $NAME"
  echo "Payload ($PAYLOAD_FILE):"
  if command -v python3 >/dev/null 2>&1; then
    python3 -m json.tool "$PAYLOAD_FILE"
  else
    jq . "$PAYLOAD_FILE"
  fi
  echo
  echo "Para aplicar: GITHUB_TOKEN=<token-admin> $0 --apply --yes"
  exit 0
fi

if [[ "$CONFIRMED" != "1" ]]; then
  echo "Recusando aplicar sem --yes (leia os pré-requisitos no deploy/README.md)." >&2
  exit 2
fi
if [[ -z "$GITHUB_TOKEN" ]]; then
  echo "Defina GITHUB_TOKEN com permissão de administração do repositório." >&2
  exit 1
fi
if [[ ! "$GITHUB_TOKEN" =~ ^[A-Za-z0-9_.-]+$ ]]; then
  echo "GITHUB_TOKEN com caracteres inesperados; recusando usá-lo." >&2
  exit 1
fi

api() {
  # $1 = método, $2 = caminho, $3 = arquivo de corpo (opcional)
  local method="$1" path="$2" body_file="${3:-}"
  local -a args=(-sS --max-time 30 -X "$method"
    -H "Accept: application/vnd.github+json"
    -H "X-GitHub-Api-Version: 2022-11-28"
    -w $'\n%{http_code}')
  if [[ -n "$body_file" ]]; then
    args+=(-H "Content-Type: application/json" --data-binary "@$body_file")
  fi
  # Token via stdin (-K -): não aparece em argv/`ps`.
  printf 'header = "Authorization: Bearer %s"\n' "$GITHUB_TOKEN" \
    | curl -K - "${args[@]}" "${GITHUB_API_URL%/}$path"
}

# Procura ruleset existente com o mesmo nome para atualizar em vez de duplicar.
existing_response="$(api GET "/repos/${GITHUB_REPO}/rulesets?per_page=100")"
existing_code="${existing_response##*$'\n'}"
existing_body="${existing_response%$'\n'*}"
if [[ "$existing_code" != "200" ]]; then
  echo "GET rulesets respondeu HTTP $existing_code:" >&2
  echo "$existing_body" >&2
  exit 1
fi

existing_id=""
if command -v python3 >/dev/null 2>&1; then
  existing_id="$(printf '%s' "$existing_body" | RULESET_NAME="$NAME" python3 -c '
import json, os, sys
for rs in json.load(sys.stdin):
    if rs.get("name") == os.environ["RULESET_NAME"]:
        print(rs["id"])
        break
')"
else
  existing_id="$(printf '%s' "$existing_body" \
    | jq -r --arg n "$NAME" 'map(select(.name == $n)) | .[0].id // empty')"
fi

if [[ -n "$existing_id" ]]; then
  echo "Atualizando ruleset existente id=$existing_id ($NAME) em $GITHUB_REPO..."
  response="$(api PUT "/repos/${GITHUB_REPO}/rulesets/${existing_id}" "$PAYLOAD_FILE")"
else
  echo "Criando ruleset '$NAME' em $GITHUB_REPO..."
  response="$(api POST "/repos/${GITHUB_REPO}/rulesets" "$PAYLOAD_FILE")"
fi
code="${response##*$'\n'}"
body="${response%$'\n'*}"
echo "HTTP $code"
echo "$body"
case "$code" in
  200|201) echo "Ruleset aplicado." ;;
  *) echo "Falha ao aplicar o ruleset." >&2; exit 1 ;;
esac
