# Roteiro manual de leitores de tela — Acessília (Etapa 7)

Este roteiro é o que **só um humano com o leitor real** pode validar:
a fala de NVDA (Windows), TalkBack (Android), VoiceOver (iOS/macOS)
e Orca (Linux). Teste automatizado (widget/integration_test) prova
árvore de semântica, foco e fluxo — **não** prova o que o leitor
fala, nem a ordem em que fala, nem se ele fala duas vezes.

Regra de honestidade: só marcar um leitor como "testado" depois de
executar este roteiro com ele e registrar o resultado na tabela do
fim. Até lá, o estado é **não testado**.

## Preparação

- Use uma conta de teste (nunca altere contas demo de produção;
  login de leitura é o máximo permitido nelas).
- Anote: aparelho/sistema, versão do app (release), versão do
  leitor de tela, velocidade de voz e se há teclado físico.
- Comece deslogado, com o app fechado.
- Em cada passo, registre **o que foi falado** (transcrição curta),
  não só "ok". Divergência do esperado = defeito, com o passo.

## Fluxo 1 — Abertura e login

1. Abrir o app. Esperado: título da tela anunciado uma vez
   ("Acessília" / boas-vindas), sem leitura duplicada do título.
2. Navegar por todos os elementos (NVDA/Orca: Tab e setas de
   leitura; TalkBack/VoiceOver: deslizar para a direita).
   Esperado: todo botão/campo com nome claro; nenhum elemento
   "sem rótulo", nenhum ícone anunciado como imagem sem nome.
3. Ativar "Entrar na sua conta". Esperado: nova tela anunciada
   ("Entrar na sua conta" / "Acesse sua conta"), foco no conteúdo
   ou no primeiro campo — não perdido no topo da tela anterior.
4. Campo de e-mail: esperado anúncio de campo editável com o
   rótulo "E-mail" (e dica, se houver, uma única vez).
5. Campo de senha: esperado "Senha", campo protegido; o botão
   "Mostrar senha" anunciado como botão com esse nome; ao ativar,
   o estado (mostrando/oculta) fica claro na fala.
6. Entrar com senha errada. Esperado: erro falado **uma vez**
   ("E-mail ou senha inválidos"), foco vai para o campo de senha
   (ou o erro é anunciado sem roubar o foco de forma confusa) e a
   tela continua sendo a de login.
7. Corrigir a senha e entrar. Esperado: painel anunciado
   ("Bem-vindo, <nome>"), sem voltar às boas-vindas anônimas e sem
   anunciar a tela de login de novo.

## Fluxo 2 — Painel e navegação

8. Percorrer o menu do painel. Esperado: cada item com nome único
   e ação clara (Materiais Acadêmicos, Meus Cursos, Disciplinas,
   Notificações, Avaliações, Certificados, Solicitações de
   Acessibilidade, Preferências de Acessibilidade, Sobre...).
   Nenhum "Abrir, Abrir, Abrir" ambíguo.
9. Abrir "Materiais Acadêmicos". Esperado: título da tela falado
   uma vez; cada material anunciado com título, disciplina e
   status; ações nomeadas pelo material (ex.: "Ouvir <título>",
   "Baixar em HTML acessível ... — <título>"), não só "Ouvir".
10. Voltar ("Voltar" na tela, gesto/botão voltar do sistema e, no
    teclado, Alt+Seta esquerda). Esperado: anúncio de retorno
    ("Voltou para: ...") uma vez e foco num lugar previsível.
11. Repetir abrir/voltar em Meus Cursos e Notificações. Esperado:
    mesmo padrão; lista vazia anunciada como vazia, não silêncio.

## Fluxo 3 — Preferências de acessibilidade

12. Abrir "Preferências de acessibilidade" (barra em qualquer
    tela). Esperado: diálogo anunciado como diálogo, título de
    nível subordinado, foco dentro do diálogo (não atrás dele).
13. Alternar alto contraste, fonte para dislexia e régua de
    leitura; mexer no tamanho da fonte. Esperado: cada controle
    anuncia nome + estado/valor atual antes e depois da mudança;
    a mudança vale na hora e persiste ao reabrir o app.
14. Fechar o diálogo. Esperado: "Preferências de acessibilidade
    fechadas" falado uma vez e foco de volta ao botão que abriu.

## Fluxo 4 — Ouvir material (TTS) e download

15. Num material processado, ativar "Ouvir <título>". Esperado:
    anúncio de geração ("Gerando o áudio...") e depois de pronto
    ("Áudio pronto. Use o botão Ouvir áudio..."), cada um uma vez;
    controles do player (reproduzir/pausar, posição) com nome e
    estado. A fala do leitor não deve brigar com o áudio do
    material (pausar o leitor ou o player tem de ser possível).
16. Baixar em HTML. Esperado: anúncio de download em andamento e
    de conclusão/erro, uma vez cada.

## Fluxo 5 — Erros e estados

17. Modo avião / sem rede, abrir uma tela nova. Esperado: erro de
    carga falado uma vez ("Não foi possível carregar a tela..."),
    com ação de tentar de novo nomeada; nada de tela muda.
18. Tela de carregamento: esperado anúncio de carregamento sem
    repetição em loop a cada atualização de status.

## Fluxo 6 — Sair e reabrir

19. "Sair da conta" (barra superior). Esperado: anúncio "Você
    saiu da sua conta" uma vez, tela de login anunciada, e o botão
    de sair some (sem sessão, sem "Sair" fantasma).
20. Entrar de novo, fechar o app por completo e reabrir.
    Esperado: abre direto no painel (sessão salva), título do
    painel anunciado, sem passar pelas boas-vindas anônimas.

## Fluxo 7 — Cadeia completa: enviar, processar, revisar, baixar, certificado

Exige três contas de teste (Professor, Revisor com permissão de
aprovar e Aluno da turma) e um arquivo de teste pequeno (PDF ou
DOCX). Nunca use material nem conta demo de produção para escrever:
enviar/aprovar/baixar aqui cria dado real. Anote o título único do
material de teste (ex.: com data e hora) para reconhecê-lo em cada
etapa e em cada conta.

### 7a. Professor envia (upload)

21. Como Professor, abrir "Materiais Acadêmicos" e ativar
    "Enviar material". Esperado: diálogo anunciado como diálogo,
    título "Enviar material", foco dentro dele; campos nomeados
    "Título do material (obrigatório)", "Disciplina
    (obrigatório)", "Categoria (obrigatório)" e "Descrição
    (opcional)".
22. Enviar sem título e sem arquivo. Esperado: erros falados uma
    vez ("Preencha o título do material." / "Selecione o arquivo
    do material."), foco no campo com erro, diálogo continua
    aberto e nada é enviado.
23. Preencher título/disciplina/categoria e ativar "Selecionar
    arquivo (obrigatório)". Esperado: seletor de arquivos do
    sistema acessível pelo leitor; ao escolher, anúncio "Arquivo
    selecionado: <nome>" uma vez e o botão passa a anunciar o
    arquivo com opção de trocar. Cancelar o seletor não apaga o
    que já foi digitado.
24. Ativar "Enviar material" do diálogo. Esperado: progresso
    anunciado sem repetição a cada por cento (nome "Progresso do
    envio do material" + valor), depois "Material enviado. Ele
    entrou na fila de processamento." uma vez, diálogo fecha e o
    foco volta a um lugar previsível da lista.

### 7b. Processamento

25. Na lista de materiais, localizar o material pelo título.
    Esperado: status falado junto do material ("Status:
    Processando" ou equivalente), e **sem** botões "Ouvir"/
    "Baixar" enquanto processa — botão que só dá erro é defeito.
26. Aguardar na mesma tela, sem recarregar. Esperado: nenhuma
    fala repetida a cada atualização silenciosa; ao terminar,
    "Processamento concluído. O status do material foi
    atualizado." uma única vez, sem roubar o foco de onde o
    leitor estava. Se falhar: "O processamento do material
    falhou..." uma vez. Se demorar além do teto: aviso para
    atualizar a tela, uma vez, sem loop.

### 7c. Revisor revisa e aprova (publica)

27. Como Revisor, abrir "Avaliações". Esperado: o material na
    fila anunciado com título, "Aguardando revisão", disciplina,
    professor e data de processamento; ação nomeada "Iniciar
    revisão de <título>", não só "Iniciar".
28. Iniciar a revisão. Esperado: confirmação/retorno falado uma
    vez e a revisão aparece em andamento com ações nomeadas pelo
    material ("Aprovar <título>", "Reprovar <título>",
    "Solicitar correção de <título>").
29. Tentar aprovar sem justificativa. Esperado: erro falado uma
    vez ("Informe a justificativa para aprovar, reprovar ou
    solicitar correção..."), foco no campo de justificativa,
    revisão continua em andamento.
30. Escrever a justificativa e ativar "Aprovar <título>".
    Esperado: diálogo de confirmação anunciado, nomeando
    material, decisão (aprovar e publicar) e a justificativa
    digitada, abrindo com "Cancelar" focado; confirmar conclui,
    o retorno é falado uma vez e o material sai da fila (foi
    publicado). Cancelar não conclui nada e devolve o foco.

### 7d. Aluno baixa o publicado

31. Como Aluno da turma, abrir "Materiais Acadêmicos" e o
    material pelo título. Esperado: status "Publicado" falado;
    antes da aprovação ele **não** aparecia para o Aluno (se
    aparecia, é defeito de escopo, registrar).
32. Percorrer as opções de download. Esperado: cada formato
    nomeado ("Baixar em HTML acessível", "Baixar em TXT (texto
    simples)", "Baixar em DOCX (Word)", "Baixar em PDF
    acessível", "Baixar em MP3 (áudio)", "Baixar em ZIP (todos
    os formatos)"), com o formato preferido marcado como tal.
33. Baixar em HTML. Esperado: "Baixando o arquivo <nome>.
    Aguarde." e depois "Arquivo <nome> baixado..." (com a pasta,
    quando houver), cada um uma vez; o arquivo abre e o conteúdo
    é o do material enviado. Erro de download também é falado
    uma vez, sem silêncio.

### 7e. Certificado

34. Abrir "Certificados" (conta com acesso). Esperado: título
    falado uma vez; lista anunciada como "Certificados emitidos
    para você" com cada item nomeado ("Ver <título do material>",
    "Emitido em <data>") ou, vazia, "Nenhum certificado" /
    "Você não possui certificados emitidos." — nunca silêncio.
35. Abrir um certificado. Esperado: "Detalhes do Certificado",
    título do material como cabeçalho, "Emitido em <data>" e
    "Status: ..." falados; "Voltar aos certificados" devolve à
    lista com anúncio de retorno.
36. Lacuna conhecida (registrar, não mascarar): hoje **não há
    botão de emitir certificado na interface** — a emissão existe
    só na API (`POST /api/v1/certificates/generate`, permissão
    `certificate_manage`) e aprovar a revisão não emite
    certificado sozinho. Neste passo, confirmar que nenhum
    controle de emissão é anunciado na tela do material/revisão/
    certificados; se a emissão pela interface for requisito, a
    ausência é o defeito a registrar. A validação pública
    (`/certificados/<hash>`, destino do QR) também deve ser
    aberta com o leitor e anunciar válido/inválido sem depender
    só de cor.

## Atalhos e navegação por cabeçalhos (teclado)

37. NVDA/Orca/VoiceOver macOS: navegar por cabeçalhos (H no
    NVDA/Orca, rotor no VoiceOver). Esperado: exatamente um título
    principal por tela e hierarquia sem saltos (H1 -> H2 -> H3).
38. Lista de botões/links do leitor (NVDA: Insert+F7). Esperado:
    todos os botões com nome compreensível fora de contexto.
39. Alt+H (ajuda de atalhos) e F5 (recarregar), se os atalhos
    estiverem ligados. Esperado: diálogo de atalhos anunciado e
    fechável com foco devolvido; recarregar anuncia a tela de novo
    uma vez, sem duplicar.

## Registro de execução

| Data | Leitor + versão | Sistema/aparelho | App (release) | Fluxos | Resultado e defeitos |
|------|-----------------|------------------|---------------|--------|----------------------|
|      | NVDA            | Windows          |               | 1–7    | não testado          |
|      | TalkBack        | Android          |               | 1–7    | não testado          |
|      | VoiceOver       | iOS              |               | 1–7    | não testado          |
|      | VoiceOver       | macOS            |               | 1–7    | não testado          |
|      | Orca            | Linux            |               | 1–7    | ver nota abaixo      |

Nota Orca/Linux (Etapa 7, 27/12/2026): na VM de desenvolvimento,
com Orca 46.1 + AT-SPI 2.52 + servidor local (banco temporário,
conta demo só local) e o app Linux real, foi verificada a árvore
AT-SPI que o Orca lê: home, login (campos "E-mail (obrigatório)" /
"Senha (obrigatório)"), login de verdade, painel e menu, com Tab
percorrendo só elementos nomeados, na ordem esperada. O Orca
registrou em debug "Screen reader on." e "Acessília frame" (fala
dummy, sem som na VM). Achado corrigido nessa verificação: botões
só de ícone com tooltip (atalhos, recarregar, sair, mostrar senha,
calendário, play/pause do áudio) apareciam como `push button ''`
sem nome no AT-SPI; agora têm nome no label (`NamedIconButton`).
Isso **não** substitui ouvir a fala do Orca num desktop real com
window manager; o fluxo completo acima continua pendente para o
Orca também. NVDA, TalkBack e VoiceOver: **não testados**.
