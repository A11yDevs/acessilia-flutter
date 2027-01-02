import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rfw/formats.dart';
import 'package:rfw/rfw.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../code_reader/code_reader_widgets.dart';
import '../data/api_service.dart';
import '../data/audio_source_uri.dart';
import '../data/file_download.dart';
import '../data/file_pick.dart';
import '../data/notification_stream.dart';
import 'accessibility_preferences.dart';
import 'audio_replay.dart';
import '../data/rfw_repository.dart';
import '../rfw/acessilia_local_widgets.dart';
import '../rfw/field_validation.dart';
part 'rfw_screen_shortcuts.dart';
part 'rfw_screen_loading.dart';
part 'rfw_screen_events_upload.dart';
part 'rfw_screen_tts_download.dart';
part 'rfw_screen_submit.dart';
part 'rfw_screen_submit_actions.dart';
part 'rfw_screen_chrome.dart';
part 'rfw_screen_body.dart';
part 'rfw_screen_audio_player.dart';
part 'rfw_message_bar.dart';

/// Page that fetches, caches, and renders a Remote Flutter Widgets screen.
class RfwScreenPage extends StatefulWidget {
  const RfwScreenPage({
    super.key,
    required this.screenId,
    required this.repository,
    this.queryParams = const <String, String>{},
    this.preferences = const AccessibilityPreferences(),
    this.onPreferencesChanged,
    this.apiService,
    this.focusContentOnLoad = true,
  });

  final String screenId;
  final RfwRepository repository;
  final Map<String, String> queryParams;

  /// Preferências atuais (para aplicar mudanças em tempo real a partir
  /// desta tela e das telas navegadas a partir dela).
  final AccessibilityPreferences preferences;

  /// Chamado quando qualquer preferência muda nesta tela; o app aplica na
  /// hora (tema, fonte, tamanho, régua) sem esperar salvar no servidor.
  final AccessibilityPreferencesChanged? onPreferencesChanged;
  final ApiService? apiService;

  /// Ao carregar, mover o foco ao conteúdo e anunciar o título (troca de
  /// tela). Falso só na tela inicial do app: ali o primeiro Tab precisa
  /// cair no skip link, sem foco roubado na abertura.
  final bool focusContentOnLoad;

  @override
  State<RfwScreenPage> createState() => _RfwScreenPageState();
}

class _RfwScreenPageState extends State<RfwScreenPage> {
  static const LibraryName _coreWidgetsName = LibraryName(<String>[
    'core',
    'widgets',
  ]);
  static const LibraryName _materialWidgetsName = LibraryName(<String>[
    'core',
    'material',
  ]);
  static const LibraryName _accessibilityWidgetsName = LibraryName(<String>[
    'acessilia',
    'accessibility',
  ]);
  static const LibraryName _formWidgetsName = LibraryName(<String>[
    'acessilia',
    'forms',
  ]);
  static const LibraryName _codeWidgetsName = LibraryName(<String>[
    'acessilia',
    'code',
  ]);
  static const LibraryName _mainName = LibraryName(<String>['main']);

  late final Runtime _runtime;
  DynamicContent _data = DynamicContent();
  final Map<String, Object> _formValues = <String, Object>{};

  /// Valores do formulário como chegaram da tela (ou como foram
  /// salvos no último envio com sucesso): a diferença para
  /// [_formValues] é o que F5/Alt+Seta descartaria em silêncio.
  Map<String, Object> _initialFormValues = <String, Object>{};
  ApiService? apiService;
  final AudioPlayer _audioPlayer = AudioPlayer();
  RfwFetchResult? _result;
  Object? _error;
  bool _isLoading = true;
  bool _isSubmitting = false;
  bool _loadInProgress = false;

  /// Atualização silenciosa enquanto houver material processando:
  /// sem isto a lista aberta ficava em "Processando" até o usuário
  /// atualizar na mão, mesmo com o servidor já em PROCESSADO.
  Timer? _processingRefreshTimer;
  Set<String> _processingIds = const <String>{};
  int _processingPollAttempts = 0;
  bool _hasLoadedOnce = false;
  bool _isLoggingOut = false;
  bool _isDownloading = false;
  Uint8List? _lastAudioBytes;

  /// Bytes já carregados no player: pausar/retomar NÃO recarrega a
  /// fonte (era isso que reiniciava a leitura do começo).
  Uint8List? _loadedAudioBytes;

  /// URI temporária da fonte carregada, para descartar o arquivo
  /// ao trocar de áudio, sair da tela ou da conta.
  Uri? _loadedAudioUri;
  bool _isPlaying = false;

  /// Trava contra toques repetidos nos controles de áudio enquanto
  /// uma operação (carregar/pausar/retomar/buscar) está em andamento.
  bool _audioControlBusy = false;
  double _playbackSpeed = 1.0;

  /// Posição sendo arrastada no slider (busca só ao soltar, sem
  /// anunciar cada passo do arrasto).
  double? _seekDragSeconds;
  StreamSubscription<PlayerState>? _playerStateSubscription;

  /// Na tela de notificações, evento SSE novo atualiza a lista em
  /// silêncio (sem roubar foco; o anúncio é do app, uma vez só).
  StreamSubscription<NotificationEvent>? _notificationSubscription;
  bool _isGeneratingAudio = false;

  /// Chave (`busyKey`) do botão cuja ação está em andamento, por
  /// tipo: só ELE anuncia carregando — os outros botões do mesmo
  /// tipo aguardam desabilitados focáveis, sem spinner próprio.
  String? _submittingBusyKey;
  String? _generatingBusyKey;
  String? _downloadingBusyKey;
  String? _audioError;
  DynamicMap? _lastTtsArguments;
  String? _lastAudioUrl;
  final FocusNode _focusNode = FocusNode();
  final FocusNode _contentFocusNode = FocusNode(
    debugLabel: 'conteudo-principal',
  );
  final FocusNode _skipLinkFocusNode = FocusNode(debugLabel: 'skip-link');
  final FocusNode _errorFocusNode = FocusNode(debugLabel: 'erro-da-tela');
  final FocusNode _audioPlayFocusNode = FocusNode(debugLabel: 'ouvir-audio');
  final FocusNode _audioRetryFocusNode = FocusNode(
    debugLabel: 'tentar-audio-de-novo',
  );
  bool _skipLinkFocused = false;
  bool _contentFocused = false;

  /// Há sessão salva neste aparelho (token): mostra "Sair da conta" na
  /// AppBar de QUALQUER tela autenticada, inclusive as profundas, onde
  /// o conteúdo SDUI não traz botão de sair (só o dashboard trazia).
  bool _hasSession = false;

  /// Botão que abre o diálogo de preferências: ao fechar o diálogo, o
  /// foco volta para ele (não para o conteúdo), para a pessoa retomar
  /// a navegação de onde estava.
  final FocusNode _preferencesButtonFocusNode = FocusNode(
    debugLabel: 'preferencias-acessibilidade',
  );
  final FocusNode _forgotPasswordFocusNode = FocusNode(
    debugLabel: 'esqueci-minha-senha',
  );

  /// Formulário da tela: validação de todos os campos no submit, com erro
  /// associado a cada campo e foco no primeiro inválido.
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final AcessiliaFormRegistry _formRegistry = AcessiliaFormRegistry();
  bool _formAttempted = false;

  /// Descarte já confirmado (PopScope libera a saída) e guarda
  /// contra dois diálogos de descarte ao mesmo tempo.
  bool _allowPop = false;
  bool _discardConfirmOpen = false;

  /// Preferências correntes: começam das do app e acompanham cada mudança
  /// feita nesta tela (para compor a próxima mudança sem perder as outras).
  late AccessibilityPreferences _preferences;

  /// Etapa 12: os métodos extraídos para extensions (arquivos part)
  /// não podem chamar o `setState` protegido de State diretamente;
  /// passam por aqui, com o mesmo comportamento.
  void _setState(VoidCallback fn) => setState(fn);

  @override
  void initState() {
    super.initState();
    _preferences = widget.preferences;
    _runtime = Runtime()
      ..update(_coreWidgetsName, createAcessiliaCoreWidgets())
      ..update(_materialWidgetsName, createAcessiliaMaterialWidgets())
      ..update(_accessibilityWidgetsName, createAcessiliaAccessibilityWidgets())
      ..update(_formWidgetsName, createAcessiliaFormWidgets())
      ..update(_codeWidgetsName, createAcessiliaCodeWidgets());
    _playerStateSubscription = _audioPlayer.playerStateStream.listen((state) {
      if (!mounted) return;
      final playing =
          state.playing && state.processingState != ProcessingState.completed;
      if (playing != _isPlaying) {
        setState(() => _isPlaying = playing);
      }
    });
    // Atalhos globais: sem elemento focado (home inicial, após
    // diálogo), a tecla não propagava até o Focus da página e
    // Alt+H/F1/F5 morriam. Handler global com guarda de rota.
    HardwareKeyboard.instance.addHandler(_hardwareKeyHandler);
    _contentFocusNode.addListener(_onContentFocusChanged);
    if (widget.screenId == 'notifications') {
      _notificationSubscription = widget.repository.notificationEvents.listen((
        event,
      ) {
        if (!mounted || event.type == 'CONNECTED') return;
        if (ModalRoute.of(context)?.isCurrent != true) return;
        unawaited(_loadScreen(silent: true));
      });
    }
    unawaited(_refreshSession());
    _loadScreen();
  }

  /// Relê a sessão salva: login/logout feitos em outra tela (ou a
  /// expiração do token) refletem na AppBar desta tela também.
  Future<void> _refreshSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString(ApiService.tokenPrefsKey);
      final hasSession = token != null && token.isNotEmpty;
      if (mounted && hasSession != _hasSession) {
        setState(() => _hasSession = hasSession);
      }
    } catch (_) {
      // Sem acesso às preferências: mantém o estado atual da AppBar.
    }
  }

  @override
  void didUpdateWidget(RfwScreenPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Preferências carregadas depois (cache/servidor) ou mudadas em outra
    // tela valem aqui também, sem perder mudanças feitas nesta tela.
    if (widget.preferences != oldWidget.preferences &&
        widget.preferences != _preferences) {
      _preferences = widget.preferences;
    }
  }

  @override
  void dispose() {
    _processingRefreshTimer?.cancel();
    HardwareKeyboard.instance.removeHandler(_hardwareKeyHandler);
    _contentFocusNode.removeListener(_onContentFocusChanged);
    _playerStateSubscription?.cancel();
    _notificationSubscription?.cancel();
    unawaited(
      _audioPlayer
          .dispose()
          .catchError((_) {})
          .whenComplete(() => deleteAudioSourceUri(_loadedAudioUri)),
    );
    _runtime.dispose();
    _MessageBar._unregisterPage(_contentFocusNode);
    _focusNode.dispose();
    _contentFocusNode.dispose();
    _skipLinkFocusNode.dispose();
    _errorFocusNode.dispose();
    _audioPlayFocusNode.dispose();
    _audioRetryFocusNode.dispose();
    _preferencesButtonFocusNode.dispose();
    _forgotPasswordFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A mensagem exibida sobrevive à troca de tela (o
    // ScaffoldMessenger a move para o Scaffold novo): o destino do
    // foco ao fechar/expirar tem de ser o conteúdo da tela ATUAL,
    // não o da tela que mostrou a mensagem (login descartado, por
    // exemplo). ModalRoute.of cria a dependência que reconstrói
    // esta página quando ela volta a ser a rota atual (pop), então
    // o registro acompanha push, pop e substituição da pilha.
    if (ModalRoute.of(context)?.isCurrent ?? true) {
      _MessageBar._registerCurrentPage(_contentFocusNode);
    }
    final screen = _result?.screen;
    final title = screen?.title ?? 'Carregando…';
    // AppBar cresce com o título quebrado em linhas, sem ellipsis.
    final appBarHeight = _appBarHeight(title);

    // Ordem de Tab explícita, na ordem visual/lógica da tela:
    // 0 = skip link (primeira parada), 1 = ações da AppBar (ajuda,
    // recarregar, sair), 2 = barra de preferências, 3 = conteúdo da
    // tela. Antes a AppBar era a ordem 3: numa lista de até 200
    // itens, ajuda/recarregar/sair só apareciam depois de tabular a
    // lista inteira. O skip link continua pulando os blocos
    // repetidos: Enter nele foca o contêiner do conteúdo e o Tab
    // seguinte é o primeiro interativo do conteúdo, sem passar pela
    // AppBar nem pelas preferências.
    // Focus externo só escuta atalhos (canRequestFocus: false).
    // PopScope: voltar do sistema/botões/atalho com formulário
    // editado confirma o descarte; limpo, sai direto (inclusive
    // gesto de voltar). No login sem nada embaixo o app também assume o
    // voltar do sistema, que senão fecharia o aplicativo. Ver
    // _onPopInvoked.
    return PopScope(
      canPop: _allowPop || (!_formIsDirty && !_isRootLogin),
      onPopInvokedWithResult: (didPop, result) =>
          unawaited(_onPopInvoked(didPop)),
      child: Focus(
        focusNode: _focusNode,
        canRequestFocus: false,
        skipTraversal: true,
        // Atalhos via HardwareKeyboard global (initState): aqui
        // duplicaria o tratamento da mesma tecla.
        child: FocusTraversalGroup(
          policy: OrderedTraversalPolicy(
            secondary: ReadingOrderTraversalPolicy(),
          ),
          child: Scaffold(
            appBar: PreferredSize(
              preferredSize: Size.fromHeight(appBarHeight),
              child: FocusTraversalOrder(
                order: const NumericFocusOrder(1),
                child: AppBar(
                  toolbarHeight: appBarHeight,
                  // Sem seta de voltar na barra: ela é lida pelo leitor
                  // de tela só como "botão", sem rótulo. Voltar é sempre
                  // o botão "Voltar" com texto no conteúdo da tela.
                  automaticallyImplyLeading: false,
                  // O AppBar já envolve o título num Semantics(header)
                  // sem nível; sem excluir, sobram DOIS cabeçalhos (um
                  // vazio, um com o texto e o nível 1 abaixo).
                  excludeHeaderSemantics: true,
                  title: Semantics(
                    header: true,
                    headingLevel: 1,
                    // Sem ellipsis nem maxLines, e softWrap explícito:
                    // o AppBar envolve o título num DefaultTextStyle
                    // com softWrap:false, então sem isto o título era
                    // cortado com ellipsis em vez de quebrar linha a
                    // 200% (a AppBar cresce via _appBarHeight).
                    child: Text(
                      title,
                      softWrap: true,
                      overflow: TextOverflow.visible,
                    ),
                  ),
                  actions: <Widget>[
                    // NamedIconButton, não IconButton+tooltip: no
                    // Linux/AT-SPI tooltip não vira nome e o Orca
                    // anuncia só "botão" (Etapa 7, app real).
                    NamedIconButton(
                      name: _preferences.keyboardShortcutsEnabled
                          ? 'Atalhos de teclado (Alt+H)'
                          : 'Atalhos de teclado',
                      icon: const Icon(Icons.keyboard_outlined),
                      onPressed: _showKeyboardHelp,
                    ),
                    NamedIconButton(
                      name: _preferences.keyboardShortcutsEnabled
                          ? 'Recarregar tela (F5)'
                          : 'Recarregar tela',
                      icon: const Icon(Icons.refresh),
                      onPressed: () => unawaited(_requestRefresh()),
                    ),
                    if (_showLogoutAction)
                      // Um nó nomeado (label, não só tooltip: no
                      // AT-SPI/Orca tooltip não é nome — Etapa 7),
                      // aria-disabled focável durante a saída: a
                      // guarda anuncia em vez de o foco sumir.
                      AcessiliaFocusLinkedControl(
                        label: _isLoggingOut
                            ? 'Saindo da conta, aguarde'
                            : 'Sair da conta',
                        hint: _isLoggingOut ? 'Carregando, aguarde' : null,
                        headingLevel: null,
                        enabled: !_isLoggingOut,
                        liveRegion: _isLoggingOut,
                        selected: null,
                        focusableWhenDisabled: true,
                        onTap: () => _handleLogout(),
                        buildControl: (FocusNode fn) => IconButton(
                          focusNode: fn,
                          tooltip: _isLoggingOut
                              ? 'Saindo da conta, aguarde'
                              : 'Sair da conta',
                          icon: const ExcludeSemantics(
                            child: Icon(Icons.logout),
                          ),
                          onPressed: () => _handleLogout(),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            body: Column(
              children: <Widget>[
                FocusTraversalOrder(
                  order: const NumericFocusOrder(0),
                  child: _buildSkipLink(),
                ),
                Expanded(
                  child: Column(
                    children: <Widget>[
                      // Na própria tela de preferências a barra some:
                      // o botão abriria um diálogo com os mesmos
                      // ajustes da tela e repetiria o título H1
                      // ("Preferências de Acessibilidade") na leitura.
                      if (widget.screenId != 'preferences')
                        FocusTraversalOrder(
                          order: const NumericFocusOrder(2),
                          child: _buildPreferencesBar(),
                        ),
                      Expanded(
                        child: FocusTraversalOrder(
                          order: const NumericFocusOrder(3),
                          child: _buildBody(screen),
                        ),
                      ),
                      // Depois do formulário, como na web (Entrar, depois
                      // "Esqueci minha senha"): última parada do conteúdo.
                      if (widget.screenId == 'login')
                        FocusTraversalOrder(
                          order: const NumericFocusOrder(3),
                          child: _buildForgotPasswordBar(),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
