FROM dart:stable

ARG GIT_COMMIT_HASH=unknown
ARG BUILD_TIME=unknown
ENV GIT_COMMIT_HASH=${GIT_COMMIT_HASH}
ENV BUILD_TIME=${BUILD_TIME}

WORKDIR /app

COPY pubspec.* ./
RUN dart pub get

COPY . .

ENV PORT=8080
EXPOSE 8080

# Shell form para expandir variáveis de ambiente no --define
ENTRYPOINT dart run --define=GIT_COMMIT_HASH=${GIT_COMMIT_HASH} --define=BUILD_TIME=${BUILD_TIME} bin/server.dart
