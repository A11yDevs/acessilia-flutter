#!/usr/bin/env bash
# Compila o núcleo do Tree-sitter + a gramática JavaScript numa única
# biblioteca dinâmica para o adaptador FFI (TreeSitterFfiParser).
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
OUT="${OUT:-build/native}"
CC="${CC:-cc}"
OS="${OS:-$(uname -s | tr '[:upper:]' '[:lower:]')}"
SRC="${SRC:-build/native/src}"

mkdir -p "$OUT" "$SRC"
if [ ! -d "$SRC/tree-sitter" ]; then
  git clone --depth 1 --branch "$TS_VERSION" https://github.com/tree-sitter/tree-sitter "$SRC/tree-sitter"
fi
if [ ! -d "$SRC/tree-sitter-javascript" ]; then
  git clone --depth 1 --branch "$JS_VERSION" https://github.com/tree-sitter/tree-sitter-javascript "$SRC/tree-sitter-javascript"
fi

case "$OS" in
  darwin) NAME=libtree_sitter_acessilia.dylib; FLAGS="-dynamiclib" ;;
  windows|mingw*|msys*) NAME=tree_sitter_acessilia.dll; FLAGS="-shared" ;;
  *) NAME=libtree_sitter_acessilia.so; FLAGS="-shared -fPIC" ;;
esac

TS="$SRC/tree-sitter/lib"
JS="$SRC/tree-sitter-javascript/src"
# shellcheck disable=SC2086
"$CC" -O2 $FLAGS -std=c11 -D_POSIX_C_SOURCE=200112L -D_DEFAULT_SOURCE \
  -I"$TS/include" -I"$TS/src" -I"$JS" \
  "$TS/src/lib.c" "$JS/parser.c" "$JS/scanner.c" \
  -o "$OUT/$NAME"

echo "OK: $OUT/$NAME"
