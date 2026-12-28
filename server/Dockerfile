# Etapa 9: imagem multi-stage com binário compilado (AOT), usuário
# não-root e HEALTHCHECK. O runtime não tem SDK Dart nem código-fonte:
# só o binário, as migrations, o openapi.json (lido em runtime de
# lib/src/data/openapi.json, relativo ao WORKDIR) e as ferramentas de
# TTS/PDF (espeak-ng, ffmpeg, fonts-liberation). O bundle fica em
# /app/bin/server + /app/lib/*.so (native assets do sqlite3).
#
# Etapa 10: bases pinadas por versao exata (Dependabot docker propoe o
# bump). dart:3.14.5 e baseado em Debian trixie, por isso o runtime e
# debian:trixie-slim — mesmo Debian/glibc do builder, sem o binario AOT
# esbarrar em glibc mais nova que a do runtime. Dart casa com o SDK do
# CI (setup-dart 3.14.5); subir os dois juntos.
# Residual declarado: tag nao e digest — dart:3.14.5/debian:trixie-slim
# sao mutaveis (sem @sha256:) e o apt-get abaixo nao pina versao de
# pacote; ver o residual completo no cabecalho do ci.yml.

FROM dart:3.14.5 AS builder

WORKDIR /build

# build-essential: o hook de native assets do pacote sqlite3 pode
# precisar compilar a amalgamation; a camada é descartada no runtime.
RUN apt-get update \
 && apt-get install -y --no-install-recommends build-essential \
 && rm -rf /var/lib/apt/lists/*

COPY pubspec.yaml pubspec.lock ./
RUN dart pub get --enforce-lockfile

# Só o que o binário precisa: nada de data/, uploads/, test/ ou
# binários commitados (o .dockerignore também barra, defesa em
# profundidade).
COPY bin/ bin/
COPY lib/ lib/
COPY migrations/ migrations/

# `dart build cli` gera o bundle AOT em /out/bundle/{bin,lib}: o
# executável em bin/server e as libs dos native assets (libsqlite3.so,
# libdartaotserver.so) em lib/, que precisam viajar juntas — o binário
# as procura em ../lib relativo a si mesmo. `dart compile exe` falha
# aqui ("does not support build hooks, use 'dart build' instead" —
# pacote sqlite3 tem build hook).
# `dart build cli` também não aceita --define: GIT_COMMIT_HASH e
# BUILD_TIME chegam ao processo por ENV no estágio runtime (abaixo),
# e o /health lê de Platform.environment.
RUN dart build cli -t bin/server.dart -o /out

FROM debian:trixie-slim AS runtime

ARG GIT_COMMIT_HASH=unknown
ARG BUILD_TIME=unknown
ENV GIT_COMMIT_HASH=${GIT_COMMIT_HASH} \
    BUILD_TIME=${BUILD_TIME}

# MP3 download: espeak-ng synthesizes pt-BR speech (Piper is used
# instead when its binary/model are mounted) and ffmpeg encodes it.
# fonts-liberation provides the TrueType font embedded in the
# tagged PDF/PDF-UA download (without it the PDF is still tagged
# but does not declare PDF/UA). libsqlite3-0 cobre o caso de o
# binário ligar na lib do sistema em vez da embutida.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates espeak-ng ffmpeg fonts-liberation libsqlite3-0 \
 && rm -rf /var/lib/apt/lists/* \
 && groupadd --gid 10001 acessilia \
 && useradd --uid 10001 --gid 10001 --no-create-home \
      --shell /usr/sbin/nologin acessilia

WORKDIR /app

# Bundle inteiro: /app/bin/server + /app/lib/*.so (native assets).
COPY --from=builder /out/bundle/ /app/
COPY migrations/ /app/migrations/
# Lido em runtime por caminho relativo ao WORKDIR (sdui_routes.dart).
COPY lib/src/data/openapi.json /app/lib/src/data/openapi.json

# data/ e uploads/ são bind mounts do host (docker-compose.yml); os
# diretórios na imagem só servem para rodar sem compose. O
# auto-deploy.sh faz chown dos bind mounts para 10001:10001 antes do
# up (arquivos criados pela imagem antiga, que rodava como root).
RUN mkdir -p /app/data /app/uploads /app/scratch/audio_cache \
 && chown -R 10001:10001 /app/data /app/uploads /app/scratch \
 && chmod 0755 /app/bin/server \
 && chmod -R a+rX /app/bin /app/lib

ENV PORT=8080 \
    DATABASE_PATH=/app/data/database.sqlite \
    MIGRATIONS_DIR=/app/migrations \
    SDUI_UPLOAD_DIR=/app/uploads \
    HOME=/tmp

USER 10001:10001
EXPOSE 8080

# O próprio binário sonda /healthz (que checa o banco) e sai 0/1;
# sem curl/wget na imagem e sem abrir o banco no healthcheck.
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD ["/app/bin/server", "--healthcheck"]

ENTRYPOINT ["/app/bin/server"]
