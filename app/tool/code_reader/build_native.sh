#!/usr/bin/env bash
# Compila o núcleo do Tree-sitter + as gramáticas (JavaScript, Python e Java) numa
# única biblioteca dinâmica para o adaptador FFI (TreeSitterFfiParser). O
# adaptador procura o símbolo `tree_sitter_<linguagem>`; para incluir outra
# linguagem, clone a gramática, acrescente-a a GRAMMARS e rode de novo.
#
# Uso (a partir de app/):
#   tool/code_reader/build_native.sh            # Linux/macOS -> build/native/
#   CC=x86_64-w64-mingw32-gcc OS=windows tool/code_reader/build_native.sh
#
# Para rodar o app, deixe a biblioteca ao lado do executável ou aponte
# TREE_SITTER_LIB para ela. No Android, inclua o .so em jniLibs.
set -euo pipefail

TS_VERSION="${TS_VERSION:-v0.25.10}"
JS_VERSION="${JS_VERSION:-v0.25.0}"
PY_VERSION="${PY_VERSION:-v0.25.0}"
JAVA_VERSION="${JAVA_VERSION:-v0.23.5}"
OUT="${OUT:-build/native}"
CC="${CC:-cc}"
OS="${OS:-$(uname -s | tr '[:upper:]' '[:lower:]')}"
SRC="${SRC:-build/native/src}"

mkdir -p "$OUT" "$SRC"
if [ ! -d "$SRC/tree-sitter" ]; then
  git clone --depth 1 --branch "$TS_VERSION" https://github.com/tree-sitter/tree-sitter "$SRC/tree-sitter"
fi
# nome:versão de cada gramática (repositório tree-sitter/tree-sitter-<nome>).
GRAMMARS="javascript:$JS_VERSION python:$PY_VERSION java:$JAVA_VERSION"
for g in $GRAMMARS; do
  name="${g%%:*}"; version="${g#*:}"
  if [ ! -d "$SRC/tree-sitter-$name" ]; then
    git clone --depth 1 --branch "$version" "https://github.com/tree-sitter/tree-sitter-$name" "$SRC/tree-sitter-$name"
  fi
done

case "$OS" in
  darwin) NAME=libtree_sitter_acessilia.dylib; FLAGS="-dynamiclib" ;;
  windows|mingw*|msys*) NAME=tree_sitter_acessilia.dll; FLAGS="-shared" ;;
  *) NAME=libtree_sitter_acessilia.so; FLAGS="-shared -fPIC" ;;
esac

TS="$SRC/tree-sitter/lib"
INCLUDES=(-I"$TS/include" -I"$TS/src")
SOURCES=("$TS/src/lib.c")
for g in $GRAMMARS; do
  name="${g%%:*}"
  dir="$SRC/tree-sitter-$name/src"
  INCLUDES+=(-I"$dir")
  SOURCES+=("$dir/parser.c")
  # Nem toda gramática tem scanner externo.
  if [ -f "$dir/scanner.c" ]; then SOURCES+=("$dir/scanner.c"); fi
done
# shellcheck disable=SC2086
"$CC" -O2 $FLAGS -std=c11 -D_POSIX_C_SOURCE=200112L -D_DEFAULT_SOURCE \
  "${INCLUDES[@]}" "${SOURCES[@]}" \
  -o "$OUT/$NAME"

echo "OK: $OUT/$NAME"
