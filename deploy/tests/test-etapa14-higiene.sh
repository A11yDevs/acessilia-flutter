#!/usr/bin/env bash
# Guarda estatica da Etapa 14 (higiene/docs): binario de release
# nao volta para o HEAD, .gitignore cobre os artefatos que o CI e
# o build local geram, README/LICENSE/SECURITY existem na raiz e
# nenhum documento volta a afirmar os numeros obsoletos da era
# pre-etapa-11 (58 endpoints / 16 testes / persistencia JSON).
#
# Uso: bash deploy/tests/test-etapa14-higiene.sh
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO_ROOT"

fail=0
err() { echo "FALHA: $*" >&2; fail=1; }

# 1. Nenhum binario/artefato de release rastreado e presente.
#    (Arquivo removido do HEAD mas ainda no indice local, pre-
#    commit, nao existe em disco e nao conta; no CI o checkout e
#    do commit, entao presente = commitado.)
while IFS= read -r f; do
  case "$f" in
    *.zip|*.tar|*.tar.gz|*.tgz|*.7z|*.rar|*.exe|*.msi|*.apk|*.aab|\
    *.deb|*.dmg|*.dll|*.so|*.dylib|*.sqlite|*.sqlite3|*.db)
      if [ -e "$f" ]; then
        err "binario/artefato rastreado no repo: $f (pacote vai para GitHub Releases)"
      fi
      ;;
  esac
done < <(git ls-files)

# 2. .gitignore cobre o que CI/build geram (inclusive os zips que
#    o CI escreve dentro de app/).
for sample in \
  app/acessilia-windows-v9.9.9.zip \
  app/acessilia-web-v9.9.9.zip \
  app/acessilia.apk \
  app/acessilia.deb \
  app/acessilia.dmg \
  server/server.exe \
  server/data/database.sqlite \
  backup.tar.gz; do
  if ! git check-ignore --no-index -q "$sample"; then
    err ".gitignore nao cobre artefato gerado: $sample"
  fi
done

# 3. Fontes binarias legitimas NAO podem ser ignoradas por engano
#    (icone/fonte novos precisam entrar no repo).
for sample in app/assets/images/novo-logo.png app/assets/fonts/Nova.otf; do
  if git check-ignore --no-index -q "$sample"; then
    err ".gitignore barra fonte legitima: $sample"
  fi
done

# 4. Documentos essenciais na raiz.
for doc in README.md LICENSE SECURITY.md; do
  if [ ! -s "$doc" ]; then
    err "documento essencial ausente/vazio na raiz: $doc"
  fi
done
if ! grep -q "MIT License" LICENSE; then
  err "LICENSE nao e o texto MIT que os docs afirmam"
fi

# 5. Numeros/afirmacoes obsoletas fora dos docs correntes.
#    PARIDADE_CHECKLIST e PORTAGEM_PLANO sao registro historico
#    datado e ficam fora de proposito.
stale='58 endpoints|58 rotas|58 routes|16 testes|16 tests|JSON persistence|passwordHash.*in JSON|server\.exe commitado'
for doc in README.md CLAUDE.md SECURITY.md app/README.md \
           docs/README.md docs/api/API_DART.md docs/api/server-api.md \
           docs/api/sdui-contract.md docs/architecture/ARCHITECTURE.md \
           docs/guides/flutter-engine.md deploy/README.md; do
  if grep -Eq "$stale" "$doc"; then
    err "afirmacao obsoleta em $doc:"
    grep -En "$stale" "$doc" >&2 || true
  fi
done

# 6. Lints: server em lints 6+ (analyze --fatal-infos no CI) e
#    app em flutter_lints 6+; regredir a versao reabre os infos
#    que a etapa 14 fechou.
if ! grep -Eq '^[[:space:]]*lints: \^([6-9]|[0-9]{2,})\.' server/pubspec.yaml; then
  err "server/pubspec.yaml: lints abaixo de 6"
fi
if ! grep -Eq '^[[:space:]]*flutter_lints: \^([6-9]|[0-9]{2,})\.' app/pubspec.yaml; then
  err "app/pubspec.yaml: flutter_lints abaixo de 6"
fi

if [ "$fail" -ne 0 ]; then
  echo "test-etapa14-higiene: FALHOU" >&2
  exit 1
fi
echo "test-etapa14-higiene: ok"
