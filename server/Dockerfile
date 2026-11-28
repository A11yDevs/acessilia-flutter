FROM dart:stable

WORKDIR /app

COPY pubspec.* ./
RUN dart pub get

COPY . .

ENV PORT=8080
EXPOSE 8080

ENTRYPOINT ["dart", "run", "bin/server.dart"]
