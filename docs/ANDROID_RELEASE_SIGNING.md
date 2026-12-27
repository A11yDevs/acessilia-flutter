# Assinatura release do Android (chave própria fixa)

O APK de release é assinado com uma **chave própria fixa do projeto**,
guardada fora do repositório e injetada no CI pelos secrets do GitHub.
Antes ele saía com a chave **debug** do Android (a mesma para qualquer
desenvolvedor), o que impede publicar em loja, permite que outra pessoa
assine um APK "atualização" e obriga a desinstalar ao trocar de chave.

> **Nunca** commite o keystore (`.jks`/`.keystore`), o `key.properties`
> ou qualquer senha. O `.gitignore` já cobre esses arquivos, mas confira
> `git status` antes de commitar. Nenhum passo do CI imprime valores de
> secrets.

## Secrets e variável no GitHub

Em **Settings → Secrets and variables → Actions** do repositório:

| Nome | Tipo | Conteúdo |
| --- | --- | --- |
| `ANDROID_KEYSTORE_BASE64` | secret | Keystore (`.jks`) inteiro, codificado em base64 |
| `ANDROID_KEYSTORE_PASSWORD` | secret | Senha do keystore |
| `ANDROID_KEY_ALIAS` | secret | Alias da chave dentro do keystore |
| `ANDROID_KEY_PASSWORD` | secret | Senha da chave (pode ser igual à do keystore, mas prefira distinta) |
| `ANDROID_SIGNING_CERT_SHA256` | **variável** (preferido) ou secret de mesmo nome | Fingerprint SHA-256 do certificado, 64 caracteres hex, com ou sem `:` |

O fingerprint é público (vai dentro de todo APK), por isso variável
basta; o CI aceita secret de mesmo nome se preferirem. Os demais são
sempre secrets.

## Como o CI usa (job `build-apk` de `.github/workflows/ci.yml`)

1. **Valida antes do build**: se qualquer secret/var acima estiver
   ausente ou vazio, o job falha nomeando o que falta — release de CI
   **nunca** cai para a chave debug.
2. Decodifica `ANDROID_KEYSTORE_BASE64` para arquivo temporário do
   runner (`$RUNNER_TEMP/android-signing/release.jks`, permissão 600,
   fora do repositório) e valida senha do keystore + alias com
   `keytool -list`, sem imprimir segredos.
3. Builda com `ANDROID_RELEASE_SIGNING_REQUIRED=true` e
   `ANDROID_KEYSTORE_PATH`/`ANDROID_KEYSTORE_PASSWORD`/
   `ANDROID_KEY_ALIAS`/`ANDROID_KEY_PASSWORD` no ambiente do passo de
   build; o Gradle (`app/android/app/build.gradle.kts`) monta o
   `signingConfigs.release` a partir disso e falha se faltar algo.
4. **Verifica o APK** com `apksigner verify --verbose --print-certs`:
   rejeita certificado `CN=Android Debug` e exige que o fingerprint
   SHA-256 seja exatamente `ANDROID_SIGNING_CERT_SHA256`.
5. Apaga o keystore temporário no fim do job, mesmo em caso de falha
   (`if: always()`).

Os jobs de teste e de PR não precisam dos secrets (PR de fork não tem
acesso a eles e continua funcionando).

## Build local

- **Sem nenhuma configuração**: o release local usa a chave debug, com
  aviso no log, só para desenvolvimento (`flutter run --release`).
  Não distribua esse APK. É o único fallback e só vale fora de build
  release de CI: com `ANDROID_RELEASE_SIGNING_REQUIRED=true` (job
  release) ou `CI=true` executando task release
  (`assembleRelease`/`bundleRelease`), a ausência de configuração é
  erro. Build debug no CI (ex.: CodeQL `assembleDebug`) não precisa
  dos secrets.
- **Com a chave própria**: crie `app/android/key.properties`
  (ignorado pelo git), por exemplo:

  ```properties
  storeFile=/caminho/absoluto/acessilia-release.jks
  storePassword=<senha do keystore>
  keyAlias=<alias>
  keyPassword=<senha da chave>
  ```

  `storeFile` relativo é resolvido a partir de `app/android/`. Em vez
  do arquivo, as variáveis de ambiente `ANDROID_KEYSTORE_PATH`,
  `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` e
  `ANDROID_KEY_PASSWORD` também funcionam e têm precedência.
- **Configuração parcial** (algum valor presente, outro faltando)
  falha sempre, local ou CI — para nunca assinar com debug por engano.

Para simular o comportamento do CI localmente:
`ANDROID_RELEASE_SIGNING_REQUIRED=true flutter build apk --release`.

## Gerando a chave (uma única vez, fora do CI)

Gere num computador confiável, **fora** da pasta do repositório, com
senhas fortes e únicas guardadas num gerenciador de senhas:

```bash
keytool -genkeypair -v \
  -keystore acessilia-release.jks \
  -alias acessilia \
  -keyalg RSA -keysize 4096 -validity 10000
```

- O alias acima é exemplo: o que vale é o cadastrado em
  `ANDROID_KEY_ALIAS`.
- **Backup é obrigatório**: guarde pelo menos duas cópias do `.jks` e
  das senhas em locais distintos e seguros (ex.: gerenciador de senhas
  + mídia offline). **Perder a chave = nunca mais atualizar o app
  instalado**; a única saída seria outra troca de chave, com nova
  desinstalação para todos os usuários.
- Fingerprint para `ANDROID_SIGNING_CERT_SHA256`:

  ```bash
  keytool -list -v -keystore acessilia-release.jks -alias acessilia
  # copie o SHA256 da seção "Certificate fingerprints"
  ```

- Base64 para `ANDROID_KEYSTORE_BASE64` (sem quebrar em linhas):

  ```bash
  base64 -w0 acessilia-release.jks
  ```

  No PowerShell:
  `[Convert]::ToBase64String([IO.File]::ReadAllBytes("acessilia-release.jks"))`.
  Cole direto no secret; não salve o base64 em arquivo do repositório
  nem cole em chat/log.

## Transição para quem já usa o app (desinstalar 1 vez)

Versões anteriores à troca eram assinadas com a chave debug; a
primeira versão com a chave própria tem assinatura diferente, e o
Android **bloqueia instalar por cima** (erro de assinatura
incompatível / "app não instalado"). Por isso, quem vem da versão
antiga precisa:

1. Fazer backup/exportar os dados locais que importam — desinstalar
   apaga os dados do app.
2. **Desinstalar o app antigo uma única vez.**
3. Instalar o APK novo.

Esse aviso vai nas notas de toda release (ver `create-release` no
CI). Da primeira versão com a chave nova em diante, as atualizações
instalam por cima normalmente, sem desinstalar — desde que a chave
nunca mude.

## Troca/rotação de chave

Trocar a chave (perda, vazamento ou rotação) repete o custo da
transição: todos os usuários desinstalam 1 vez. Se houver vazamento,
gere uma chave nova, atualize os cinco secrets/variável acima e avise
nas notas da release. Não há revogação para APK distribuído fora de
loja: quem tiver a chave antiga pode assinar APKs com ela, por isso o
backup e as senhas precisam ficar restritos aos mantenedores.

## Checklist da primeira release com a chave nova

- [ ] Keystore gerado fora do repositório e com backup em 2 locais.
- [ ] Cinco itens da tabela cadastrados no GitHub (fingerprint como
      variável ou secret).
- [ ] Push na `main` gera o APK e o passo
      "Verify APK signing certificate (apksigner)" passa.
- [ ] Notas da release exibem o aviso de desinstalar 1 vez.
- [ ] Instalação limpa do APK da release testada num aparelho/emulador.
