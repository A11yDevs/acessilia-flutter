# Auto-Deploy Pull-Based (GitOps)

Este diretório contém a configuração para que o **próprio servidor** monitore o repositório no GitHub (`origin/main`) e atualize a produção automaticamente quando houver um novo commit — sem que o GitHub precise de acesso SSH ou credenciais do seu servidor.

## Como funciona com segurança

1. **GitHub Actions CI** ([`.github/workflows/ci.yml`](../.github/workflows/ci.yml)): valida `dart analyze`, `dart test`, `flutter analyze` e `flutter test` em todo push/PR para `main`.
2. **Sem credenciais expostas no GitHub:** o servidor apenas consulta o repositório remoto (`git fetch`). Como o repositório é público, não precisa nem de token de escrita.
3. **Lock de concorrência (`flock`):** evita que duas atualizações rodem ao mesmo tempo.
4. **Build antes do restart:** `docker compose build sdui-server` roda antes de substituir o container em produção. Se o build falhar, a versão antiga continua no ar.
5. **Verificação `/health`:** após subir o novo container, o script valida `http://127.0.0.1:${PORT}/health`.
6. **Retry automático:** o último commit implantado com sucesso fica em `/var/lib/acessilia-flutter/last-deployed`. Se build ou health falharem, o marcador não avança e o timer tenta de novo a cada 2 minutos até o deploy passar.
7. **Uploads persistentes:** `docker-compose.yml` monta `./server/uploads` em `/app/uploads` (e `./server/data` em `/app/data`), então arquivos enviados/processados sobrevivem à recriação do container. Antes do `up`, o script para o serviço e copia os uploads do container atual para `server/uploads/` sobrescrevendo arquivos parciais de tentativas anteriores (o container parado é a fonte da verdade) — isso migra os arquivos antigos que viviam só na camada gravável do container. Se a cópia falhar, o deploy aborta sem recriar o container, religa o serviço e o timer tenta de novo.

## Passo a passo no Servidor Linux

1. **Clone o repositório em `/opt/acessilia-flutter`:**
   ```bash
   sudo git clone https://github.com/A11yDevs/acessilia-flutter.git /opt/acessilia-flutter
   cd /opt/acessilia-flutter
   cp .env.example .env
   # Ajuste PORT apenas se 8080 já estiver em uso no host
   chmod +x deploy/auto-deploy.sh
   ```

2. **Suba o container inicial do servidor:**
   ```bash
   docker compose up -d --build
   ```

3. **Ative o verificador automático (Systemd Timer a cada 2 minutos):**
   ```bash
   sudo cp deploy/acessilia-flutter-deploy.service /etc/systemd/system/
   sudo cp deploy/acessilia-flutter-deploy.timer /etc/systemd/system/
   sudo systemctl daemon-reload
   sudo systemctl enable --now acessilia-flutter-deploy.timer
   ```

4. **Acompanhar logs:**
   ```bash
   journalctl -u acessilia-flutter-deploy.service -f
   ```

## Acesso externo em produção (Apache reverse proxy)

O firewall da rede libera apenas a porta **80** para fora e ela já é usada pelo Apache. Por isso o servidor RFW **não abre portas públicas**: ele fica em `127.0.0.1:${PORT}` e o Apache já existente encaminha um subcaminho.

- URL pública: `https://www.acessilia3.inf.ufg.br/app/`
- Mapeamento (o Apache remove o prefixo `/app/`):
  `https://www.acessilia3.inf.ufg.br/app/api/v1/screens/home` → `http://127.0.0.1:8080/api/v1/screens/home`
- Configuração de exemplo para colar no VirtualHost que atende o domínio: [`apache-acessilia.conf`](./apache-acessilia.conf).
- Habilite os módulos (Debian/Ubuntu): `sudo a2enmod proxy proxy_http headers` e recarregue o Apache.
- Health público: `https://www.acessilia3.inf.ufg.br/app/health`.
- Nenhuma porta nova precisa ser liberada no firewall; o Apache já é o ponto de entrada.

> Ajuste `PORT` no `.env` se `8080` já estiver em uso no host e mantenha a mesma porta no `ProxyPass` do Apache.
> Se o Apache rodar em container, `127.0.0.1` não funciona: coloque os serviços na mesma rede Docker e use `sdui-server:8080` no `ProxyPass`.
