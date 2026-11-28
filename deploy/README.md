# Auto-Deploy Pull-Based (GitOps)

Este diretório contém a configuração para que o **próprio servidor** monitore o repositório no GitHub (`origin/main`) e atualize a produção automaticamente quando houver um novo commit — sem que o GitHub precise de acesso SSH ou credenciais do seu servidor.

## Como funciona com segurança

1. **GitHub Actions CI** ([`.github/workflows/ci.yml`](../.github/workflows/ci.yml)): valida `dart analyze`, `dart test`, `flutter analyze` e `flutter test` em todo push/PR para `main`.
2. **Sem credenciais expostas no GitHub:** o servidor apenas consulta o repositório remoto (`git fetch`). Como o repositório é público, não precisa nem de token de escrita.
3. **Lock de concorrência (`flock`):** evita que duas atualizações rodem ao mesmo tempo.
4. **Build antes do restart:** `docker compose build sdui-server` roda antes de substituir o container em produção. Se o build falhar, a versão antiga continua no ar.
5. **Verificação `/health`:** após subir o novo container, o script valida `http://127.0.0.1:${PORT}/health`.

## Passo a passo no Servidor Linux

1. **Clone o repositório em `/opt/acessilia-flutter`:**
   ```bash
   sudo git clone https://github.com/A11yDevs/acessilia-flutter.git /opt/acessilia-flutter
   cd /opt/acessilia-flutter
   cp .env.example .env
   # Edite .env se quiser trocar PORT=8080
   chmod +x deploy/auto-deploy.sh
   ```

2. **Suba o container inicial:**
   ```bash
   docker compose up -d --build
   ```

3. **Ative o verificador automático (Systemd Timer a cada 2 minutos):**
   ```bash
   sudo cp deploy/acessilia-deploy.service /etc/systemd/system/
   sudo cp deploy/acessilia-deploy.timer /etc/systemd/system/
   sudo systemctl daemon-reload
   sudo systemctl enable --now acessilia-deploy.timer
   ```

4. **Acompanhar logs:**
   ```bash
   journalctl -u acessilia-deploy.service -f
   ```
