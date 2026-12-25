FROM dart:stable

ARG GIT_COMMIT_HASH=unknown
ARG BUILD_TIME=unknown
ENV GIT_COMMIT_HASH=${GIT_COMMIT_HASH}
ENV BUILD_TIME=${BUILD_TIME}

WORKDIR /app

# MP3 download: espeak-ng synthesizes pt-BR speech (Piper is used
# instead when its binary/model are mounted) and ffmpeg encodes it.
# fonts-liberation provides the TrueType font embedded in the
# tagged PDF/PDF-UA download (without it the PDF is still tagged
# but does not declare PDF/UA).
RUN apt-get update \
 && apt-get install -y --no-install-recommends espeak-ng ffmpeg \
      fonts-liberation \
 && rm -rf /var/lib/apt/lists/*

COPY pubspec.* ./
RUN dart pub get

COPY . .

ENV PORT=8080
EXPOSE 8080

# Shell form para expandir variáveis de ambiente no --define
ENTRYPOINT dart run --define=GIT_COMMIT_HASH=${GIT_COMMIT_HASH} --define=BUILD_TIME=${BUILD_TIME} bin/server.dart
