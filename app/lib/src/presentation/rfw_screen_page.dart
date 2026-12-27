import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rfw/formats.dart';
import 'package:rfw/rfw.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/api_service.dart';
import '../data/audio_source_uri.dart';
import '../data/file_download.dart';
import '../data/file_pick.dart';
import '../data/notification_stream.dart';
import 'accessibility_preferences.dart';
import '../data/rfw_repository.dart';
import '../rfw/acessilia_local_widgets.dart';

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

  @override
  void initState() {
    super.initState();
    _preferences = widget.preferences;
    _runtime = Runtime()
      ..update(_coreWidgetsName, createAcessiliaCoreWidgets())
      ..update(_materialWidgetsName, createAcessiliaMaterialWidgets())
      ..update(_accessibilityWidgetsName, createAcessiliaAccessibilityWidgets())
      ..update(_formWidgetsName, createAcessiliaFormWidgets());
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

  bool _hardwareKeyHandler(KeyEvent event) {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return false;
    return _handleKeyEvent(_focusNode, event) == KeyEventResult.handled;
  }

  void _onContentFocusChanged() {
    // Borda só com o contêiner como foco primário (skip link):
    // hasFocus também é true com descendente focado e desenhava
    // a borda na tela inteira durante o Tab no conteúdo.
    final primary = _contentFocusNode.hasPrimaryFocus;
    if (mounted && primary != _contentFocused) {
      setState(() => _contentFocused = primary);
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    // Esc fecha a mensagem exibida (SnackBar), mesmo com os atalhos
    // desligados: é a saída de teclado de uma mensagem persistente,
    // sem precisar tabular até o fim da tela atrás dela. Diálogo
    // aberto não passa por aqui (a rota da página não é a atual),
    // então o Esc continua fechando o diálogo primeiro.
    if (event.logicalKey == LogicalKeyboardKey.escape &&
        _MessageBar.isVisible) {
      _MessageBar.dismiss(fallbackFocus: _contentFocusNode);
      return KeyEventResult.handled;
    }
    // Atalhos desligados nas preferências (WCAG 2.1.4): nenhuma tecla
    // é interceptada; recarregar/ajuda continuam nos botões da AppBar
    // e voltar continua no botão "Voltar" do conteúdo da tela.
    if (!_preferences.keyboardShortcutsEnabled) {
      return KeyEventResult.ignored;
    }
    final alt = HardwareKeyboard.instance.isAltPressed;
    if (event.logicalKey == LogicalKeyboardKey.f5) {
      // F5 não descarta formulário editado em silêncio: com foco
      // num campo de texto o atalho é ignorado (anunciado); fora
      // dele, formulário editado pede confirmação antes.
      unawaited(_requestRefresh(fromShortcut: true));
      return KeyEventResult.handled;
    }
    // Alt+1: ir direto ao conteúdo principal (equivale ao skip link).
    if (alt && event.logicalKey == LogicalKeyboardKey.digit1) {
      _focusMainContent();
      return KeyEventResult.handled;
    }
    // Alt+M: ir direto aos botões da mensagem exibida (Manter/Fechar).
    // Sem isto eles só existiam no FIM da ordem de Tab — atrás de uma
    // lista de até 200 itens, inalcançáveis antes de a mensagem
    // expirar. Fechar devolve o foco a onde a pessoa estava.
    if (alt && event.logicalKey == LogicalKeyboardKey.keyM) {
      return _MessageBar.focusControls(fallbackFocus: _contentFocusNode)
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    // Alt+H / F1: ajuda de atalhos de teclado.
    if ((alt && event.logicalKey == LogicalKeyboardKey.keyH) ||
        event.logicalKey == LogicalKeyboardKey.f1) {
      _showKeyboardHelp();
      return KeyEventResult.handled;
    }
    // Alt+Seta esquerda: voltar, com a mesma proteção do F5 —
    // ignorado (anunciado) com foco em campo de texto e, com
    // formulário editado, só volta depois de confirmar o descarte.
    if (alt && event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      unawaited(_requestBackFromShortcut());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// O foco está num campo de texto editável? Atalho de
  /// recarregar/voltar aí dentro é ignorado: é onde a pessoa está
  /// digitando, e Alt+Seta também é navegação de texto.
  bool get _focusInEditableText {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return false;
    var editable = false;
    context.visitAncestorElements((element) {
      if (element.widget is EditableText) editable = true;
      return !editable;
    });
    return editable;
  }

  /// Formulário editado desde que a tela carregou (ou desde o
  /// último envio salvo): recarregar/voltar descartaria isso.
  bool get _formIsDirty {
    final keys = <String>{..._initialFormValues.keys, ..._formValues.keys};
    for (final key in keys) {
      if (!_formValuesEqual(_initialFormValues[key], _formValues[key])) {
        return true;
      }
    }
    return false;
  }

  bool _formValuesEqual(Object? a, Object? b) {
    String normalize(Object? value) {
      if (value == null) return '';
      if (value is List) return value.map(normalize).join(',');
      final text = value.toString().trim();
      // Data inicial em ISO e a mesma data escolhida no calendário
      // (dia/mês/ano) são o mesmo valor, não uma edição.
      final date = _parseFormDate(text);
      if (date != null) return date.toIso8601String();
      return text;
    }

    return normalize(a) == normalize(b);
  }

  DateTime? _parseFormDate(String text) {
    final br = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(text);
    final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(text);
    final int day, month, year;
    if (br != null) {
      day = int.parse(br.group(1)!);
      month = int.parse(br.group(2)!);
      year = int.parse(br.group(3)!);
    } else if (iso != null) {
      year = int.parse(iso.group(1)!);
      month = int.parse(iso.group(2)!);
      day = int.parse(iso.group(3)!);
    } else {
      return null;
    }
    final date = DateTime(year, month, day);
    return date.year == year && date.month == month && date.day == day
        ? date
        : null;
  }

  /// Confirmação de descarte: Cancelar focado (Enter acidental não
  /// descarta) e, ao cancelar, o foco volta para onde estava.
  Future<bool> _confirmDiscardEditedForm(String action) async {
    final previousFocus = FocusManager.instance.primaryFocus;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Semantics(
          header: true,
          headingLevel: 2,
          child: const Text('Descartar alterações?'),
        ),
        content: Text(
          'Você editou este formulário e ainda não salvou. '
          'Se $action agora, as alterações não salvas serão '
          'descartadas.',
        ),
        actions: <Widget>[
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Continuar editando'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('Descartar e $action'),
          ),
        ],
      ),
    );
    if (confirmed != true && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && previousFocus?.context != null) {
          previousFocus!.requestFocus();
        }
      });
    }
    return confirmed ?? false;
  }

  /// Recarregar pedido pela pessoa (F5, botão da barra, evento
  /// refresh da tela): nunca descarta formulário editado sem
  /// confirmar; pelo atalho, com foco em campo de texto, é
  /// ignorado e anunciado em vez de destruir o que foi digitado.
  Future<void> _requestRefresh({bool fromShortcut = false}) async {
    if (_loadInProgress) {
      _announce('A tela já está carregando. Aguarde.');
      return;
    }
    // Formulário limpo recarrega direto, mesmo com foco em campo:
    // não há edição para perder. Só o editado é ignorado aqui
    // (fora do campo, ele pede confirmação abaixo).
    if (fromShortcut && _focusInEditableText && _formIsDirty) {
      _announce(
        'Recarregar ignorado para não perder o que você está '
        'digitando neste campo. Saia do campo e use F5 de novo '
        'para recarregar.',
      );
      return;
    }
    if (_formIsDirty && !await _confirmDiscardEditedForm('recarregar a tela')) {
      return;
    }
    if (mounted) await _loadScreen(isRefresh: true);
  }

  /// Alt+Seta esquerda: mesma proteção do F5 para voltar.
  /// Formulário limpo volta direto, mesmo com foco em campo.
  Future<void> _requestBackFromShortcut() async {
    if (!Navigator.of(context).canPop()) return;
    if (_focusInEditableText && _formIsDirty) {
      _announce(
        'Voltar ignorado enquanto você está num campo de texto, '
        'para não perder o que digitou. Saia do campo e use '
        'Alt+Seta para a esquerda de novo para voltar.',
      );
      return;
    }
    await _requestBack();
  }

  /// Voltar por qualquer caminho (botão Voltar da tela, botão do
  /// cliente, Alt+Seta, voltar do sistema): passa pelo PopScope
  /// da página, que confirma o descarte se o formulário foi
  /// editado e volta direto se está limpo.
  Future<void> _requestBack() async {
    if (!mounted || !Navigator.of(context).canPop()) return;
    await Navigator.of(context).maybePop();
  }

  /// PopScope: formulário editado não sai em silêncio por
  /// NENHUM caminho de voltar (inclusive o voltar do sistema,
  /// que não passa pelos botões nem pelos atalhos).
  Future<void> _onPopInvoked(bool didPop) async {
    if (didPop || _allowPop || _discardConfirmOpen) return;
    if (!_formIsDirty) {
      setState(() => _allowPop = true);
      // O PopScope precisa reconstruir (canPop true) antes do
      // maybePop, senão a rota ainda se diz impedida de sair.
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) await Navigator.of(context).maybePop();
      return;
    }
    _discardConfirmOpen = true;
    final confirmed = await _confirmDiscardEditedForm('voltar à tela anterior');
    _discardConfirmOpen = false;
    if (!confirmed || !mounted) return;
    setState(() => _allowPop = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) await Navigator.of(context).maybePop();
  }

  /// Skip link / Alt+1: foca o contêiner do conteúdo principal (fora
  /// da ordem de Tab; o próximo Tab vai ao primeiro interativo) E
  /// anuncia o título da tela. O contêiner em si não tem semântica,
  /// então sem o anúncio o destino era silencioso para o leitor.
  /// [announceTitle] é falso quando outra mensagem já vai ser lida
  /// (ex.: retorno de um envio), para não anunciar duas coisas.
  void _focusMainContent({bool announceTitle = true}) {
    _contentFocusNode.requestFocus();
    if (!announceTitle) return;
    final title = _result?.screen.title.trim() ?? '';
    _announce(
      title.isEmpty
          ? 'Conteúdo principal${_listCountSuffix()}'
          : 'Conteúdo principal: $title${_listCountSuffix()}',
    );
  }

  /// Contagem da lista principal da tela, quando o contrato SDUI a
  /// expõe (`data.items`): " 42 itens na lista." para a pessoa saber
  /// o tamanho da lista antes de percorrê-la item a item. Só no
  /// estado de conteúdo (ready/sem estado): em loading/error/empty a
  /// tela já anuncia o próprio estado, e items pode vir de reserva.
  String _listCountSuffix() {
    final data = _result?.screen.initialData;
    if (data == null) return '';
    final state = data['state'];
    if (state != null && state != 'ready') return '';
    final items = data['items'];
    if (items is! List || items.isEmpty) return '';
    return items.length == 1
        ? ' 1 item na lista.'
        : ' ${items.length} itens na lista.';
  }

  void _showKeyboardHelp() {
    final shortcutsOn = _preferences.keyboardShortcutsEnabled;
    final text = shortcutsOn
        ? 'Tab e Shift+Tab: navegar entre elementos interativos.\n'
              'Enter ou Espaço: ativar botão ou item selecionado.\n'
              'Alt+1: ir direto ao conteúdo principal.\n'
              'Alt+M: ir aos botões da mensagem exibida '
              '(Manter mensagem / Fechar mensagem).\n'
              'Esc: fechar a mensagem exibida.\n'
              'Alt+Seta para a esquerda: voltar à tela anterior.\n'
              'F5: recarregar a tela.\n'
              'Com formulário editado e não salvo, F5 e Alt+Seta '
              'pedem confirmação antes de descartar; com o foco '
              'num campo de texto, eles são ignorados.\n'
              'Alt+H ou F1: mostrar esta ajuda.\n'
              'Alt+R: mostrar ou esconder a régua de leitura (quando '
              'ativada nas preferências).\n'
              'Alt+Seta para cima/baixo: mover a régua de leitura '
              '(com Shift, passo maior).\n'
              'Alt+Home / Alt+End: régua para o topo ou fim da tela.\n'
              '\n'
              'Você pode desligar estes atalhos em Preferências de '
              'acessibilidade, no botão acima do conteúdo de qualquer '
              'tela.\n'
              '\n'
              'Precisa de ajuda?\n'
              'Depois de entrar na sua conta, use Solicitações de '
              'Acessibilidade no menu principal para pedir ajuda com um '
              'material. Se não conseguir entrar na conta, procure a '
              'equipe de acessibilidade da sua instituição.'
        : 'Os atalhos de teclado (F5, F1 e combinações com Alt) estão '
              'desligados nas suas preferências. Tab e Shift+Tab '
              'continuam navegando entre elementos interativos, e '
              'Enter ou Espaço ativa o elemento selecionado. '
              'Esc continua fechando a mensagem exibida, e os botões '
              'Manter mensagem e Fechar mensagem continuam na ordem '
              'de Tab e na navegação do leitor de tela. '
              'Recarregar e esta ajuda continuam nos botões da barra '
              'superior. Para religar os atalhos, use Preferências de '
              'acessibilidade, no botão acima do conteúdo de qualquer '
              'tela.\n'
              '\n'
              'Precisa de ajuda?\n'
              'Depois de entrar na sua conta, use Solicitações de '
              'Acessibilidade no menu principal para pedir ajuda com um '
              'material. Se não conseguir entrar na conta, procure a '
              'equipe de acessibilidade da sua instituição.';
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Semantics(
          header: true,
          headingLevel: 2,
          child: const Text('Atalhos de teclado'),
        ),
        content: SingleChildScrollView(child: Text(text)),
        actions: <Widget>[
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  /// Status por id nos dados da tela (lista: metaLabel; detalhe:
  /// statusMessage), para distinguir conclusão de falha.
  Map<String, String> _statusByIdIn(Map<String, Object> data) {
    final byId = <String, String>{};
    final items = data['items'];
    if (items is List) {
      for (final item in items) {
        if (item is Map) {
          byId['${item['id'] ?? ''}'] = '${item['metaLabel'] ?? ''}';
        }
      }
    }
    final message = '${data['statusMessage'] ?? ''}';
    if (message.isNotEmpty) {
      // Detalhe pronto: Ouvir liberado marca o desfecho de sucesso;
      // statusMessage sozinha é genérica demais para anunciar.
      byId['detalhe'] = data['listenState'] == 'ready'
          ? 'Processado $message'
          : message;
    }
    return byId;
  }

  bool _isProcessingLabel(String label) =>
      label.contains('Processando') ||
      label.contains('Aguardando processamento') ||
      label.contains('Status: Enviado') ||
      label.contains('ainda está sendo processado');

  void _scheduleProcessingRefresh() {
    _processingRefreshTimer?.cancel();
    if (_processingIds.isEmpty) return;
    if (widget.screenId != 'materials' &&
        widget.screenId != 'material_detail') {
      return;
    }
    // Teto com backoff: material travado não gera fetch para sempre.
    if (_processingPollAttempts >= 36) {
      _announce(
        'O material continua em processamento. '
        'Atualize a tela para verificar novamente.',
      );
      return;
    }
    final seconds = _processingPollAttempts < 12
        ? 5
        : _processingPollAttempts < 24
        ? 15
        : 30;
    _processingRefreshTimer = Timer(Duration(seconds: seconds), () {
      if (!mounted) return;
      // Rota coberta (detalhe sobre a lista) não busca nem anuncia;
      // só reagenda para quando voltar a ser a tela atual.
      if (ModalRoute.of(context)?.isCurrent != true) {
        _scheduleProcessingRefresh();
        return;
      }
      _processingPollAttempts++;
      unawaited(_loadScreen(silent: true));
    });
  }

  Future<void> _loadScreen({
    bool isRefresh = false,
    bool silent = false,
  }) async {
    if (_loadInProgress) {
      // Polling não morre porque um load manual estava em andamento.
      if (silent) _scheduleProcessingRefresh();
      return;
    }
    _loadInProgress = true;
    if (mounted && !silent) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }

    try {
      final result = await widget.repository.fetchScreen(
        widget.screenId,
        queryParams: widget.queryParams,
      );
      if (!mounted) return;

      // Painel pedindo login mesmo com token salvo (resposta nova do
      // servidor, não cache/offline): a sessão expirou ou foi
      // revogada. Limpar o token morto para o app não abrir no
      // painel nem mostrar "Sair da conta" de uma sessão que o
      // servidor já não reconhece.
      if (widget.screenId == 'dashboard' &&
          !result.isFromCache &&
          !result.isOfflineFallback &&
          result.screen.initialData['state'] == 'error' &&
          result.screen.initialData['errorAction'] == 'login') {
        final prefs = await SharedPreferences.getInstance();
        final token = prefs.getString(ApiService.tokenPrefsKey);
        if (token != null && token.isNotEmpty) {
          await widget.repository.clearCachedScreensAndSession();
          if (!mounted) return;
        }
      }

      // Servidor responde 200 com payload de erro (sessão expirada
      // vira state:error/errorAction:login, não 401): no polling
      // silencioso isso NÃO pode trocar a tela em silêncio.
      if (silent && result.screen.initialData['state'] == 'error') {
        if (result.screen.initialData['errorAction'] == 'login') {
          _processingRefreshTimer?.cancel();
          _announce(
            'Sua sessão expirou. Entre novamente para '
            'acompanhar o processamento.',
          );
        } else {
          _scheduleProcessingRefresh();
        }
        return;
      }

      // Polling silencioso que cai em forbidden/not_found (permissão
      // revogada no meio): não trocar a tela em silêncio nem seguir
      // buscando — anunciar e parar, mantendo o que está na tela.
      if (silent &&
          (result.screen.screenId == 'forbidden' ||
              result.screen.screenId == 'not_found')) {
        _processingRefreshTimer?.cancel();
        _announce(
          'Você não tem mais acesso a esta tela. '
          'Volte e entre novamente se precisar.',
          assertive: true,
        );
        return;
      }

      // Refresh silencioso nunca serve cache/offline: status velho
      // fingindo atual é pior que manter o que já está na tela.
      if (silent && (result.isFromCache || result.isOfflineFallback)) {
        _scheduleProcessingRefresh();
        return;
      }

      final library = parseLibraryFile(result.screen.rfwtxt);
      _runtime.update(_mainName, library);

      _formValues.clear();
      for (final entry in result.screen.initialData.entries) {
        if (entry.key == 'form' && entry.value is Map) {
          final rawForm = entry.value as Map;
          for (final field in rawForm.entries) {
            if (field.value != null) {
              _formValues[field.key.toString()] = field.value as Object;
            }
          }
        }
      }
      _initialFormValues = Map<String, Object>.from(_formValues);
      // Estado de andamento do CLIENTE dentro dos dados da tela:
      // os botões de submit/TTS/download da tela remota leem
      // data.isSubmitting/isGeneratingAudio/isDownloading no
      // isLoading deles, então o botão que a pessoa apertou é quem
      // anuncia "carregando, aguarde" e fica desabilitado — não um
      // indicador solto longe do foco. O cliente vence o servidor:
      // é ele quem sabe se há envio/geração/download em curso.
      _data = DynamicContent(<String, Object>{
        ...result.screen.initialData,
        'isSubmitting': _isSubmitting,
        'isGeneratingAudio': _isGeneratingAudio,
        'isDownloading': _isDownloading,
      });
      _formAttempted = false;

      final previousProcessing = _processingIds;
      final statusById = _statusByIdIn(result.screen.initialData);
      _processingIds = <String>{
        for (final entry in statusById.entries)
          if (_isProcessingLabel(entry.value)) entry.key,
      };
      if (!silent || _processingIds.difference(previousProcessing).isNotEmpty) {
        _processingPollAttempts = 0;
      }
      _scheduleProcessingRefresh();

      setState(() {
        _result = result;
        _isLoading = false;
      });

      if (silent) {
        // Só anuncia o desfecho real: falha não é "concluído" e
        // material que sumiu da lista não anuncia nada.
        final outcomes = <String>{};
        for (final id in previousProcessing.difference(_processingIds)) {
          final label = statusById[id] ?? '';
          if (label.contains('Falha') || label.contains('falhou')) {
            outcomes.add('falha');
          } else if (label.contains('Processado') ||
              label.contains('Publicado') ||
              label.contains('Aprovado') ||
              label.contains('Aguardando revisão')) {
            outcomes.add('concluido');
          }
        }
        if (outcomes.contains('concluido')) {
          _announce(
            'Processamento concluído. '
            'O status do material foi atualizado.',
          );
        }
        if (outcomes.contains('falha')) {
          _announce(
            'O processamento do material falhou. '
            'O status foi atualizado.',
          );
        }
      }

      // Troca de tela/refresh: foco vai para o conteúdo principal e o
      // título da tela é anunciado, para o leitor de tela não ficar preso
      // no elemento da tela anterior.
      final title = result.screen.title.trim();
      final announcement =
          (isRefresh || _hasLoadedOnce ? 'Tela atualizada: $title' : title) +
          _listCountSuffix();
      final shouldFocus = !silent && (widget.focusContentOnLoad || isRefresh);
      _hasLoadedOnce = true;
      if (shouldFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _contentFocusNode.requestFocus();
          if (title.isNotEmpty) _announce(announcement);
        });
      }
    } catch (error) {
      if (!mounted) return;
      if (silent) {
        // Sessão expirada não é transitório: para o polling em vez
        // de buscar para sempre escondendo o erro de autenticação.
        if ('$error'.contains('precisa entrar')) {
          _processingRefreshTimer?.cancel();
          _announce(
            'Sua sessão expirou. Entre novamente para '
            'acompanhar o processamento.',
          );
          return;
        }
        // Falha transitória no polling: mantém a tela e tenta de novo.
        _scheduleProcessingRefresh();
        return;
      }
      setState(() {
        _error = error;
        _isLoading = false;
      });
      // Canal único de anúncio: a região viva do estado de erro no
      // corpo da tela. Anunciar aqui também duplicava a leitura.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _errorFocusNode.requestFocus();
      });
    } finally {
      _loadInProgress = false;
      unawaited(_refreshSession());
    }
  }

  /// Anuncia uma mensagem ao leitor de tela (API atual, por view;
  /// SemanticsService.announce foi descontinuado).
  void _announce(String message, {bool assertive = false}) {
    if (!mounted || message.trim().isEmpty) return;
    if (!MediaQuery.supportsAnnounceOf(context)) return;
    SemanticsService.sendAnnouncement(
      View.of(context),
      message,
      Directionality.of(context),
      assertiveness: assertive ? Assertiveness.assertive : Assertiveness.polite,
    );
  }

  /// Mostra uma mensagem visível E anunciada por UM canal só: a
  /// região viva do SnackBar. (Antes também chamava sendAnnouncement
  /// com o mesmo texto e o leitor lia a mensagem duas vezes.)
  /// Com [focusContent], o foco também volta ao conteúdo principal
  /// (sucesso/erro de envio), sem anúncio extra do título.
  ///
  /// Tempo operável (WCAG 2.2.1), sem ação inalcançável no fim do
  /// Tab: mensagem importante ([assertive]: erros e o caminho do
  /// arquivo baixado) é PERSISTENTE — fica até a pessoa fechar no
  /// botão "Fechar mensagem" ou com Esc. Mensagem comum fica 20s e
  /// tem "Manter mensagem", que cancela o prazo sem reexibir (e sem
  /// reanunciar) a mensagem. Alt+M leva o foco direto a esses
  /// botões de qualquer ponto da tela; fechar devolve o foco a onde
  /// a pessoa estava. Mensagem nova substitui a anterior em vez de
  /// enfileirar atrás de uma mantida. Ver [_MessageBar].
  void _showMessage(
    String message, {
    bool assertive = false,
    bool focusContent = false,
  }) {
    if (!mounted) return;
    _MessageBar.show(
      context,
      message,
      persistent: assertive,
      shortcutsEnabled: _preferences.keyboardShortcutsEnabled,
      // Destino do foco se a mensagem fechar/expirar/for substituída
      // com o foco nos botões dela sem ter vindo do Alt+M: o conteúdo
      // desta tela, nunca o início da ordem de Tab (skip link).
      fallbackFocus: _contentFocusNode,
    );
    if (focusContent) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusMainContent(announceTitle: false);
      });
    }
  }

  /// Traduz erros técnicos para uma frase compreensível. Nunca exibir
  /// `'$error'`, códigos internos ou stack traces para o usuário.
  String _friendlyError(Object error, String action) {
    // Mensagem do servidor já escrita para o usuário é aproveitada,
    // sem o invólucro técnico: "Exception: ..." cru nunca vai para
    // a tela, e código HTTP solto na frase também não.
    if (error is ApiException) {
      final message = error.message.trim().replaceFirst(
        RegExp(r'^(Api)?Exception:\s*'),
        '',
      );
      final looksTechnical =
          message.isEmpty ||
          message.contains('ApiException(') ||
          message.contains('\n#') ||
          RegExp(r'\b(400|401|403|404|409|413|422|500|502|503)\b')
              .hasMatch(message);
      if (!looksTechnical) return message;
    }
    final text = error.toString().toLowerCase();
    if (text.contains('socket') ||
        text.contains('connection') ||
        text.contains('network') ||
        text.contains('timeout') ||
        text.contains('timed out')) {
      return 'Sem conexão com o servidor ao $action. '
          'Verifique sua internet e tente novamente.';
    }
    if (text.contains('401') ||
        text.contains('403') ||
        text.contains('unauthorized') ||
        text.contains('forbidden')) {
      return 'Você não tem permissão para $action. '
          'Entre novamente e tente outra vez.';
    }
    if (text.contains('404')) {
      return 'Não encontramos o que você procura ao $action.';
    }
    if (text.contains('500') || text.contains('502') || text.contains('503')) {
      return 'O servidor teve um problema ao $action. '
          'Tente novamente em alguns minutos.';
    }
    return 'Não foi possível $action. Tente novamente.';
  }

  Future<void> _handleEvent(String name, DynamicMap arguments) async {
    switch (name) {
      case 'logout':
      case 'signOut':
        await _handleLogout();
      case 'navigate':
        // "Sair" disfarçado de navegação também desloga de verdade.
        if (arguments['logout'] == true) {
          await _handleLogout();
          return;
        }
        final targetScreenId = arguments['screenId'] as String?;
        if (targetScreenId == null || targetScreenId.isEmpty) return;
        // Cancelar/Voltar que navega (discardForm da tela) também
        // confirma o descarte do formulário editado, como o
        // botão Voltar e o voltar do sistema.
        if (arguments['discardForm'] == true &&
            _formIsDirty &&
            !await _confirmDiscardEditedForm('sair desta tela')) {
          return;
        }
        if (arguments['discardForm'] == true) _markFormSaved();
        // O diálogo de descarte acima é um gap assíncrono: sem esta
        // guarda o Navigator.of(context) abaixo usa um context que
        // pode já ter saído da árvore (use_build_context_synchronously).
        if (!mounted) return;

        final query = <String, String>{};
        for (final entry in arguments.entries) {
          if (entry.key != 'screenId' &&
              entry.key != 'endpoint' &&
              entry.key != 'discardForm' &&
              entry.value != null) {
            query[entry.key] = entry.value.toString();
          }
        }

        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => RfwScreenPage(
              screenId: targetScreenId,
              queryParams: query,
              repository: widget.repository,
              apiService: widget.apiService,
              preferences: _preferences,
              onPreferencesChanged: _applyPreferences,
            ),
          ),
        );
        // Voltou para esta tela: foco e anúncio de onde a pessoa está,
        // em vez de foco perdido no elemento que abriu a outra tela.
        unawaited(_refreshSession());
        if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) {
          final title = _result?.screen.title.trim() ?? '';
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _contentFocusNode.requestFocus();
            if (title.isNotEmpty) {
              _announce('Voltou para: $title${_listCountSuffix()}');
            }
          });
        }
      case 'back':
        // Botão Voltar da tela: mesma confirmação de descarte
        // do voltar do sistema (PopScope), não pop direto.
        await _requestBack();
      case 'refresh':
        await _requestRefresh();
      case 'fieldChanged':
        final key = arguments['key'] as String?;
        final value = arguments['value'];
        if (key != null && value != null) {
          final wasDirty = _formIsDirty;
          _formValues[key] = value;
          // Preferência aplica na hora (não é edição pendente):
          // vira o novo ponto limpo, sem pedir descarte ao sair.
          const preferenceKeys = <String>{
            'highContrast',
            'contrastMode',
            'dyslexiaFont',
            'fontSize',
            'preferredDownloadFormat',
            'readingRuler',
          };
          if (preferenceKeys.contains(key)) {
            _initialFormValues[key] = value;
          }
          // Mexeu numa data: o erro de conjunto (término antes
          // do início) cai até a próxima validação no envio.
          if (key == 'startDate' || key == 'endDate') {
            _formRegistry.clearExternalErrors();
          }
          // Sem fontSizeLabel aqui: o slider do cliente já mostra
          // "Tamanho da fonte: Xpx" ao vivo (visível e anunciado);
          // um segundo rótulo da tela duplicava a leitura.
          _data.update('form', Map<String, Object>.from(_formValues));
          _applyPreferenceField(key, value);
          // PopScope lê o estado editado no build: reconstruir
          // quando ele muda (e rearmar a confirmação se a pessoa
          // voltou a editar depois de um descarte confirmado
          // que não saiu da tela).
          if (_formIsDirty != wasDirty && mounted) {
            setState(() {
              if (_formIsDirty) _allowPop = false;
            });
          }
        }
      case 'submit':
        final endpoint =
            arguments['endpoint'] as String? ?? '/api/v1/actions/submit';
        await _submitForm(endpoint, arguments);
      case 'tts':
        await _handleTtsEvent(arguments);
      case 'playAudio':
        await _handlePlayAudioEvent(arguments);
      case 'download':
        await _handleDownloadEvent(arguments);
      case 'uploadMaterial':
        await _showUploadMaterialDialog();
    }
  }

  /// Preferências mudam na hora (sem esperar o botão Salvar): contraste,
  /// fonte para dislexia, tamanho da fonte e régua de leitura.
  void _applyPreferenceField(String key, Object value) {
    switch (key) {
      case 'highContrast':
        if (value is bool) {
          _applyPreferences(
            _preferences.copyWith(
              highContrast: value,
              contrastMode: value ? 'high' : 'normal',
            ),
          );
        }
      case 'contrastMode':
        // A tela pode enviar bool (interruptor) ou 'high'/'normal'.
        final high = value == true || value == 'high';
        _applyPreferences(
          _preferences.copyWith(
            highContrast: high,
            contrastMode: high ? 'high' : 'normal',
          ),
        );
      case 'dyslexiaFont':
        if (value is bool) {
          _applyPreferences(_preferences.copyWith(dyslexiaFont: value));
        }
      case 'fontSize':
        if (value is num) {
          _applyPreferences(_preferences.copyWith(fontSize: value.toDouble()));
        }
      case 'readingRuler':
        if (value is bool) {
          _applyPreferences(_preferences.copyWith(readingRuler: value));
        }
      case 'keyboardShortcutsEnabled':
        if (value is bool) {
          _applyPreferences(
            _preferences.copyWith(keyboardShortcutsEnabled: value),
          );
        }
      case 'preferredDownloadFormat':
        if (value is String) {
          _applyPreferences(
            _preferences.copyWith(preferredDownloadFormat: value),
          );
        }
    }
  }

  /// Envio de material (Professor): formulário acessível com título,
  /// disciplina, categoria, descrição e seletor de arquivo; envia
  /// multipart e anuncia o resultado ao leitor de tela.
  /// Retorno VISÍVEL (não só anúncio ao leitor) quando o envio está
  /// bloqueado: diálogo com foco no botão Fechar.
  Future<void> _showUploadBlocked(String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Enviar material'),
        content: Semantics(liveRegion: true, child: Text(message)),
        actions: [
          ElevatedButton(
            autofocus: true,
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  Future<void> _showUploadMaterialDialog() async {
    final api = widget.apiService;
    if (api == null) {
      await _showUploadBlocked('Envio indisponível nesta tela.');
      return;
    }
    List<Map<String, dynamic>> subjects;
    try {
      subjects = await api.uploadSubjects();
    } catch (error) {
      if (mounted) {
        await _showUploadBlocked(
          _friendlyError(error, 'carregar suas disciplinas'),
        );
      }
      return;
    }
    if (!mounted) return;
    if (subjects.isEmpty) {
      await _showUploadBlocked(
        'Você não tem disciplina vinculada para enviar material. '
        'Peça à coordenação para vincular uma turma a você.',
      );
      return;
    }
    final titleController = TextEditingController();
    final descriptionController = TextEditingController();
    final titleFocusNode = FocusNode(debugLabel: 'titulo-do-material');
    final fileFocusNode = FocusNode(debugLabel: 'arquivo-do-material');
    final sendFocusNode = FocusNode(debugLabel: 'enviar-material');
    int? subjectId = subjects.first['id'] as int?;
    var category = 'OUTRO';
    PickedUploadFile? picked;
    var sending = false;
    var picking = false;
    // Erro de cada obrigatório fica associado ao campo/arquivo dele
    // (não um texto solto no fim do diálogo), com o foco levado ao
    // primeiro que falta. Erro do servidor é outra coisa: mensagem
    // amigável em região viva, foco de volta ao botão de enviar.
    String? titleError;
    String? fileError;
    String? serverError;
    // Progresso do envio (0.0 a 1.0); null = ainda não enviando.
    double? uploadProgress;
    const categories = <String, String>{
      'SLIDE': 'Slides',
      'LIVRO': 'Livro',
      'APOSTILA': 'Apostila',
      'EXERCICIO': 'Exercício',
      'AVALIACAO': 'Avaliação',
      'ARTIGO': 'Artigo',
      'OUTRO': 'Outro',
    };
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            Future<void> send() async {
              if (sending || picking) {
                _announce('O envio já está em andamento. Aguarde.');
                return;
              }
              final missingTitle = titleController.text.trim().isEmpty;
              final missingFile = picked == null;
              if (missingTitle || missingFile) {
                setDialogState(() {
                  titleError = missingTitle
                      ? 'Preencha o título do material.'
                      : null;
                  fileError = missingFile
                      ? 'Selecione o arquivo do material.'
                      : null;
                  serverError = null;
                });
                // Foco no que falta, na ordem do formulário: o
                // leitor anuncia o campo/botão já com o erro dele.
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!dialogContext.mounted) return;
                  if (missingTitle) {
                    titleFocusNode.requestFocus();
                  } else {
                    fileFocusNode.requestFocus();
                  }
                });
                return;
              }
              setDialogState(() {
                sending = true;
                titleError = null;
                fileError = null;
                serverError = null;
                uploadProgress = 0;
              });
              try {
                await api.uploadMaterial(
                  title: titleController.text.trim(),
                  subjectId: subjectId!,
                  category: category,
                  filename: picked!.name,
                  bytes: await picked!.readAsBytes(),
                  description: descriptionController.text,
                  onProgress: (fraction) {
                    // Só reconstrói quando o percentual inteiro
                    // muda: progresso fino não vira enxurrada de
                    // rebuild nem de anúncio ao leitor de tela.
                    final percent = (fraction * 100).round();
                    if (!dialogContext.mounted ||
                        percent == ((uploadProgress ?? 0) * 100).round()) {
                      return;
                    }
                    setDialogState(() => uploadProgress = fraction);
                  },
                );
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop();
                }
                _announce(
                  'Material enviado. Ele entrou na fila de processamento.',
                );
                await _loadScreen(isRefresh: true);
              } catch (error) {
                if (!dialogContext.mounted) return;
                setDialogState(() {
                  sending = false;
                  uploadProgress = null;
                  // Nunca a exceção crua: mensagem do servidor
                  // escrita para a pessoa, ou a tradução amigável.
                  serverError = _friendlyError(error, 'enviar o material');
                });
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (dialogContext.mounted) sendFocusNode.requestFocus();
                });
              }
            }

            final scheme = Theme.of(context).colorScheme;
            Widget fieldError(String error) => ExcludeSemantics(
              child: Text(
                error,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: scheme.error),
              ),
            );

            Future<void> pickFile() async {
              if (sending || picking) {
                _announce(
                  sending
                      ? 'O envio já está em andamento. Aguarde.'
                      : 'A seleção de arquivo já está em andamento. '
                            'Aguarde.',
                );
                return;
              }
              setDialogState(() {
                picking = true;
                serverError = null;
              });
              try {
                final result = await pickUploadFile();
                if (result != null && dialogContext.mounted) {
                  setDialogState(() {
                    picked = result;
                    fileError = null;
                  });
                  _announce('Arquivo selecionado: ${result.name}');
                }
              } on StateError catch (error) {
                // Falha ao selecionar é erro DO arquivo: fica
                // associada ao botão, com o foco nele.
                if (dialogContext.mounted) {
                  setDialogState(() => fileError = error.message);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (dialogContext.mounted) {
                      fileFocusNode.requestFocus();
                    }
                  });
                }
              } finally {
                if (dialogContext.mounted) {
                  setDialogState(() => picking = false);
                }
              }
            }

            final fileLabel = picking
                ? 'Selecionando arquivo, aguarde'
                : picked == null
                ? 'Selecionar arquivo (obrigatório)'
                : 'Arquivo selecionado: ${picked!.name}. Trocar arquivo';

            return PopScope(
              canPop: !sending,
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): () {
                    if (!sending) Navigator.of(dialogContext).pop();
                  },
                },
                child: AlertDialog(
                  title: Semantics(
                    header: true,
                    headingLevel: 2,
                    child: const Text('Enviar material'),
                  ),
                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          isRequired: true,
                          hint: titleError,
                          validationResult: titleError != null
                              ? ui.SemanticsValidationResult.invalid
                              : ui.SemanticsValidationResult.none,
                          child: TextField(
                            controller: titleController,
                            focusNode: titleFocusNode,
                            autofocus: true,
                            // Somente leitura durante o envio: o
                            // foco não some como sumiria desabilitado.
                            readOnly: sending,
                            onChanged: (value) {
                              if (titleError != null &&
                                  value.trim().isNotEmpty) {
                                setDialogState(() => titleError = null);
                              }
                            },
                            decoration: InputDecoration(
                              // Obrigatório em texto, não só por cor
                              // ou asterisco.
                              labelText: 'Título do material (obrigatório)',
                              error: titleError == null
                                  ? null
                                  : fieldError(titleError!),
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Semantics(
                          isRequired: true,
                          child: DropdownButtonFormField<int>(
                            initialValue: subjectId,
                            icon: const ExcludeSemantics(
                              child: Icon(Icons.arrow_drop_down),
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Disciplina (obrigatório)',
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              for (final subject in subjects)
                                DropdownMenuItem<int>(
                                  value: subject['id'] as int,
                                  child: Text(
                                    '${subject['code']} - ${subject['name']}',
                                  ),
                                ),
                            ],
                            onChanged: sending
                                ? null
                                : (value) =>
                                      setDialogState(() => subjectId = value),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Semantics(
                          isRequired: true,
                          child: DropdownButtonFormField<String>(
                            initialValue: category,
                            icon: const ExcludeSemantics(
                              child: Icon(Icons.arrow_drop_down),
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Categoria (obrigatório)',
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              for (final entry in categories.entries)
                                DropdownMenuItem<String>(
                                  value: entry.key,
                                  child: Text(entry.value),
                                ),
                            ],
                            onChanged: sending
                                ? null
                                : (value) => setDialogState(
                                    () => category = value ?? 'OUTRO',
                                  ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: descriptionController,
                          readOnly: sending,
                          decoration: const InputDecoration(
                            labelText: 'Descrição (opcional)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 16),
                        AcessiliaFocusLinkedControl(
                          label: fileLabel,
                          hint: picking ? 'Carregando, aguarde' : fileError,
                          headingLevel: null,
                          enabled: !sending && !picking,
                          focusableWhenDisabled: sending || picking,
                          liveRegion: picking,
                          selected: null,
                          isRequired: true,
                          validationResult: fileError != null
                              ? ui.SemanticsValidationResult.invalid
                              : ui.SemanticsValidationResult.none,
                          focusNode: fileFocusNode,
                          onTap: sending || picking ? null : pickFile,
                          buildControl: (focusNode) => OutlinedButton(
                            focusNode: focusNode,
                            // Guarda anuncia; null tiraria o foco.
                            onPressed: pickFile,
                            child: Text(fileLabel),
                          ),
                        ),
                        if (fileError != null) ...[
                          const SizedBox(height: 8),
                          fieldError(fileError!),
                        ],
                        if (sending && uploadProgress != null) ...[
                          const SizedBox(height: 16),
                          // Progresso visível e consultável pelo
                          // leitor (valor semântico), sem live
                          // region: anunciar cada percentual
                          // atropelaria quem usa leitor de tela.
                          Semantics(
                            label: 'Progresso do envio do material',
                            value:
                                '${(uploadProgress! * 100).round()} por cento',
                            child: ExcludeSemantics(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  LinearProgressIndicator(
                                    value: uploadProgress,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Enviando material: '
                                    '${(uploadProgress! * 100).round()}%',
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                        if (serverError != null) ...[
                          const SizedBox(height: 16),
                          Semantics(
                            liveRegion: true,
                            child: Text(serverError!),
                          ),
                        ],
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: sending
                          ? () => _announce(
                              'O envio já está em andamento. Aguarde.',
                            )
                          : () => Navigator.of(dialogContext).pop(),
                      child: const Text('Cancelar'),
                    ),
                    AcessiliaFocusLinkedControl(
                      label: 'Enviar material',
                      hint: sending ? 'Enviando material, aguarde' : null,
                      headingLevel: null,
                      enabled: !sending && !picking,
                      focusableWhenDisabled: sending || picking,
                      liveRegion: sending,
                      selected: null,
                      focusNode: sendFocusNode,
                      onTap: sending || picking ? null : send,
                      buildControl: (focusNode) => ElevatedButton(
                        focusNode: focusNode,
                        // Guarda anuncia; null tiraria o foco de
                        // quem apertou Enviar durante o envio.
                        onPressed: send,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            if (sending) ...<Widget>[
                              const ExcludeSemantics(
                                child: SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            const Text('Enviar material'),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    titleController.dispose();
    descriptionController.dispose();
    titleFocusNode.dispose();
    fileFocusNode.dispose();
    sendFocusNode.dispose();
  }

  Future<void> _handleTtsEvent(DynamicMap arguments) async {
    // Toque repetido enquanto já gera: não gera de novo, mas também
    // não é silêncio — a pessoa ouve que já está em andamento.
    if (_isGeneratingAudio) {
      _announce('O áudio já está sendo gerado. Aguarde.');
      return;
    }
    final api = widget.apiService;
    final text = arguments['text'] as String?;
    if (api == null || text == null || text.trim().isEmpty) {
      _setAudioError(
        'Não há texto para ler em voz alta nesta tela.',
        retryArguments: arguments,
      );
      return;
    }
    _lastTtsArguments = arguments;
    _lastAudioUrl = null;
    final voice = arguments['voice'] as String? ?? 'pt_BR-cadu-medium';
    final rate = (arguments['rate'] as num?)?.toDouble() ?? 1.0;
    setState(() => _audioError = null);
    _setGeneratingAudio(true, busyKey: arguments['busyKey'] as String?);
    _announce('Gerando o áudio do texto. Aguarde.');
    try {
      final result = await api.synthesizeTts(
        text: text,
        voice: voice,
        rate: rate,
      );
      if (!mounted) return;
      if (result.audioBytes.isEmpty) {
        _setAudioError(
          'O servidor não devolveu áudio para este texto. '
          'Tente novamente.',
          retryArguments: arguments,
        );
        return;
      }
      setState(() {
        unawaited(_audioPlayer.pause().catchError((_) {}));
        _lastAudioBytes = result.audioBytes;
        _loadedAudioBytes = null;
        _isPlaying = false;
      });
      _setGeneratingAudio(false);
      _announce('Áudio pronto. Use o botão Ouvir áudio para reproduzir.');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _audioPlayFocusNode.requestFocus();
      });
    } catch (error) {
      if (!mounted) return;
      _setAudioError(
        _friendlyError(error, 'gerar o áudio do texto'),
        retryArguments: arguments,
      );
    }
  }

  Future<void> _handlePlayAudioEvent(DynamicMap arguments) async {
    if (_isGeneratingAudio) {
      _announce('O áudio já está sendo gerado. Aguarde.');
      return;
    }
    final url = arguments['url'] as String?;
    if (url == null || url.isEmpty) {
      _setAudioError('Não há áudio para reproduzir nesta tela.');
      return;
    }
    _lastAudioUrl = url;
    _lastTtsArguments = null;
    setState(() => _audioError = null);
    _setGeneratingAudio(true, busyKey: arguments['busyKey'] as String?);
    _announce('Baixando o áudio. Aguarde.');
    try {
      final bytes = await widget.repository.downloadAudio(url);
      if (!mounted) return;
      if (bytes == null || bytes.isEmpty) {
        _setAudioError(
          'Não foi possível baixar o áudio. Verifique a conexão e '
          'tente novamente.',
          retryUrl: url,
        );
        return;
      }
      setState(() {
        unawaited(_audioPlayer.pause().catchError((_) {}));
        _lastAudioBytes = bytes;
        _loadedAudioBytes = null;
        _isPlaying = false;
      });
      _setGeneratingAudio(false);
      _announce('Áudio pronto. Use o botão Ouvir áudio para reproduzir.');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _audioPlayFocusNode.requestFocus();
      });
    } catch (error) {
      if (!mounted) return;
      _setAudioError(_friendlyError(error, 'baixar o áudio'), retryUrl: url);
    }
  }

  /// Evento `download` {url, filename} da tela (ex.: baixar backup):
  /// baixa com o Bearer da sessão só da mesma origem do servidor,
  /// salva o arquivo, tenta abrir e anuncia cada etapa. O foco fica
  /// onde a pessoa está (no botão), sem roubar a navegação.
  Future<void> _handleDownloadEvent(DynamicMap arguments) async {
    if (_isDownloading) {
      _announce('Um download já está em andamento. Aguarde.');
      return;
    }
    final url = arguments['url'] as String?;
    if (url == null || url.trim().isEmpty) {
      _showMessage('Não há arquivo para baixar nesta tela.', assertive: true);
      return;
    }
    final filename = sanitizeDownloadFilename(
      arguments['filename'] as String?,
      fallback: _filenameFromUrl(url),
    );
    _setDownloading(true, busyKey: arguments['busyKey'] as String?);
    _announce('Baixando o arquivo $filename. Aguarde.');
    try {
      final bytes = await widget.repository.downloadFile(url);
      final saved = await saveAndOpenDownload(bytes: bytes, filename: filename);
      if (!mounted) return;
      final where = saved.path == null
          ? 'Arquivo ${saved.filename} baixado.'
          : 'Arquivo ${saved.filename} baixado e salvo em '
                '${saved.path}.';
      // O caminho onde o arquivo foi salvo é informação que a pessoa
      // precisa reler no seu ritmo: persistente até fechar.
      _showMessage(
        saved.opened ? '$where Abrindo o arquivo.' : where,
        assertive: true,
      );
    } catch (error) {
      if (!mounted) return;
      final message = error is RfwSubmitException
          ? error.message
          : error is StateError
          ? error.message
          : _friendlyError(error, 'baixar o arquivo');
      _showMessage(message, assertive: true);
    } finally {
      if (mounted) _setDownloading(false);
    }
  }

  /// Nome de reserva a partir do último trecho do caminho da URL.
  String _filenameFromUrl(String url) {
    final segments = Uri.tryParse(url)?.pathSegments ?? const <String>[];
    for (final segment in segments.reversed) {
      if (segment.contains('.')) return segment;
    }
    return 'arquivo-baixado';
  }

  /// Erro de áudio/TTS tratado na tela: mensagem visível em região viva,
  /// anunciada, com botão de tentar de novo focado — nunca só um aviso
  /// passageiro nem silêncio.
  void _setAudioError(
    String message, {
    DynamicMap? retryArguments,
    String? retryUrl,
  }) {
    if (!mounted) return;
    if (retryArguments != null) _lastTtsArguments = retryArguments;
    if (retryUrl != null) _lastAudioUrl = retryUrl;
    setState(() => _audioError = message);
    _setGeneratingAudio(false);
    // Canal único: a região viva do cartão de erro. O foco vai ao
    // botão de tentar de novo (que anuncia o próprio rótulo); um
    // sendAnnouncement aqui lia o erro duas vezes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _audioRetryFocusNode.requestFocus();
    });
  }

  Future<void> _retryAudio() async {
    if (_isGeneratingAudio || _audioControlBusy) {
      _announce('O áudio já está sendo gerado. Aguarde.');
      return;
    }
    final ttsArguments = _lastTtsArguments;
    if (ttsArguments != null) {
      await _handleTtsEvent(ttsArguments);
      return;
    }
    final url = _lastAudioUrl;
    if (url != null) {
      await _handlePlayAudioEvent(<String, Object>{'url': url});
      return;
    }
    // Erro foi na reprodução do áudio já gerado: tenta reproduzir de novo.
    if (_lastAudioBytes != null) {
      setState(() => _audioError = null);
      await _togglePlayback();
    }
  }

  /// "Sair" desloga de verdade: encerra a sessão no servidor, limpa token
  /// e cache de telas, descarta a pilha de navegação e vai para o login.
  /// Preferências de acessibilidade locais são mantidas (valem pré-login).
  Future<void> _handleLogout() async {
    if (_isLoggingOut) {
      _announce('Você já está saindo da conta. Aguarde.');
      return;
    }
    _isLoggingOut = true;
    _processingRefreshTimer?.cancel();
    if (mounted) setState(() {});
    try {
      await _audioPlayer.stop();
    } catch (_) {
      // Áudio já parado: segue o logout.
    }
    try {
      await widget.apiService?.logout();
    } catch (_) {
      // O logout local abaixo acontece de qualquer forma.
    }
    await widget.repository.clearCachedScreensAndSession();
    _formValues.clear();
    _lastAudioBytes = null;
    _loadedAudioBytes = null;
    unawaited(deleteAudioSourceUri(_loadedAudioUri));
    _loadedAudioUri = null;
    _audioError = null;
    if (!mounted) return;
    _announce('Você saiu da sua conta.');
    await Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (_) => RfwScreenPage(
          screenId: 'login',
          repository: widget.repository,
          apiService: widget.apiService,
          preferences: _preferences,
          onPreferencesChanged: _applyPreferences,
        ),
      ),
      (route) => false,
    );
  }

  /// Valida o formulário antes de qualquer envio. Erro fica associado ao
  /// campo (errorText), o resumo é anunciado e o foco vai para o primeiro
  /// campo inválido.
  bool _validateFormBeforeSubmit() {
    if (!_formRegistry.hasFields) return true;
    final formState = _formKey.currentState;
    var invalid = _formRegistry.invalidFields;
    // Período com término antes do início: cada data sozinha é
    // válida, o conjunto não. O erro mora NO campo de término
    // (hint + inválido + texto visível, como aria-describedby),
    // não só numa mensagem solta: ao focar o término, o leitor
    // anuncia rótulo + erro associados.
    final startDate = _parseFormDate('${_formValues['startDate'] ?? ''}');
    final endDate = _parseFormDate('${_formValues['endDate'] ?? ''}');
    if (startDate != null && endDate != null && endDate.isBefore(startDate)) {
      _formRegistry
          .fieldContaining('término')
          ?.setExternalError
          ?.call(
            'A data de término é anterior à data de início. '
            'Corrija a data de término.',
          );
      invalid = _formRegistry.invalidFields;
    }
    if (invalid.isEmpty) {
      formState?.validate();
      return true;
    }
    setState(() => _formAttempted = true);
    // Mostra os erros junto de cada campo — inclusive os que
    // não são FormField (grupo de caixas obrigatório).
    for (final entry in invalid) {
      entry.field.showError?.call();
    }
    formState?.validate();
    final first = invalid.first;
    // Resumo visível (SnackBar) sem repetir o erro do campo, que
    // já está associado a ele: repetir anunciaria duas vezes.
    final summary = invalid.length == 1
        ? 'Há 1 campo com erro. Corrija o campo ${first.field.label}.'
        : 'Há ${invalid.length} campos com erro. '
              'Comece pelo campo ${first.field.label}.';
    _showMessage(summary, assertive: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) first.field.focusNode.requestFocus();
    });
    return false;
  }

  /// Enter no campo de senha (ou submitOnEnter) pede o envio à página.
  void _submitRequestedFromField() {
    if (widget.screenId == 'login') {
      _submitForm('/api/v1/actions/login');
    }
  }

  void _setSubmitting(bool value, {String? busyKey}) {
    _isSubmitting = value;
    _submittingBusyKey = value ? busyKey : null;
    // Espelha nos dados da tela: o botão de submit (isLoading:
    // data.isSubmitting) desabilita e anuncia no próprio botão.
    // Qual botão é o dele vem do busyKey no AcessiliaBusyScope.
    _data.update('isSubmitting', value);
    if (mounted) setState(() {});
  }

  void _setGeneratingAudio(bool value, {String? busyKey}) {
    _isGeneratingAudio = value;
    _generatingBusyKey = value ? busyKey : null;
    _data.update('isGeneratingAudio', value);
    if (mounted) setState(() {});
  }

  void _setAudioControlBusy(bool value) {
    if (mounted) setState(() => _audioControlBusy = value);
  }

  void _setDownloading(bool value, {String? busyKey}) {
    _isDownloading = value;
    _downloadingBusyKey = value ? busyKey : null;
    _data.update('isDownloading', value);
    if (mounted) setState(() {});
  }

  /// Envio concluído com sucesso: o que está no formulário vira o
  /// novo ponto limpo (F5 depois de salvar não pede confirmação
  /// para descartar o que já foi salvo).
  void _markFormSaved() {
    _initialFormValues = Map<String, Object>.from(_formValues);
  }

  /// Foco pós-erro de login, depois do frame (o SnackBar entrando
  /// não rouba o foco): e-mail inválido/vazio volta ao e-mail;
  /// senha errada/vazia vai ao campo de senha.
  void _focusLoginField({required bool email}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (email) {
        _formRegistry.focusEmailField();
      } else {
        _formRegistry.focusPasswordField();
      }
    });
  }

  Future<void> _submitForm(String endpoint, [DynamicMap? arguments]) async {
    if (_isSubmitting) {
      _announce('Um envio já está em andamento. Aguarde.');
      return;
    }
    if (endpoint == '/api/v1/auth/logout' ||
        endpoint == '/api/v1/actions/logout') {
      await _handleLogout();
      return;
    }
    // Remover função de um usuário é destrutivo: confirmar antes de
    // enviar, com Cancelar focado (Enter acidental não remove).
    if (Uri.tryParse(endpoint)?.path == '/api/v1/admin/user-roles/remove') {
      final confirmed = await _confirmRoleRemoval(
        userName: arguments?['userName'] as String?,
        roleLabel: arguments?['roleLabel'] as String?,
      );
      if (!confirmed || !mounted) return;
    }
    // Nenhum envio sai com campo inválido: erro no campo, anúncio do
    // resumo e foco no primeiro campo com erro. Exceções: botões de
    // status da fila e iniciar revisão não são o formulário da tela
    // (a justificativa vazia da conclusão não pode bloquear iniciar
    // outra revisão). Concluir valida: justificativa é obrigatória.
    final isRequestStatus =
        Uri.tryParse(endpoint)?.path == '/api/v1/solicitacoes/status';
    ReviewSubmitAction? reviewAction;
    try {
      reviewAction = RfwRepository.tryParseReviewEndpoint(endpoint);
    } on ArgumentError {
      _showMessage(
        'Este envio não é permitido pelo aplicativo.',
        assertive: true,
        focusContent: true,
      );
      return;
    }
    // Encerrar revisão superada também ignora o formulário: não
    // decide o conteúdo e a justificativa (de outra revisão em
    // andamento, se houver campo na tela) não pode bloquear nem
    // acompanhar o encerramento.
    final closesSuperseded =
        reviewAction is ConcludeReviewAction &&
        reviewAction.conclusion == ReviewConclusion.superada;
    final bypassesForm =
        isRequestStatus ||
        reviewAction is StartReviewAction ||
        closesSuperseded;
    if (!bypassesForm && !_validateFormBeforeSubmit()) return;
    // Concluir revisão é decisão com efeito imediato (publica,
    // reprova ou devolve para correção) e o campo de justificativa
    // é único para todas as revisões em andamento: confirmar
    // nomeando material, decisão e justificativa antes de enviar,
    // para a justificativa não ir para o material errado.
    if (reviewAction is ConcludeReviewAction) {
      final notes = closesSuperseded
          ? ''
          : ((_formValues['reviewNotes'] as String?) ?? '').trim();
      if (notes.isEmpty && !closesSuperseded) {
        _showMessage(
          'Informe a justificativa para aprovar, reprovar ou '
          'solicitar correção.',
          assertive: true,
          focusContent: true,
        );
        return;
      }
      final confirmed = await _confirmReviewConclusion(
        action: reviewAction,
        materialTitle: arguments?['materialTitle'] as String?,
        decisionLabel: arguments?['decisionLabel'] as String?,
        notes: notes,
      );
      if (!confirmed || !mounted) return;
    }
    _setSubmitting(true, busyKey: arguments?['busyKey'] as String?);

    final api = widget.apiService;
    if (api != null && reviewAction != null) {
      await _submitReview(api, reviewAction);
      _setSubmitting(false);
      return;
    }

    // Rotas com resposta tipada são tratadas pelo ApiService.
    if (api != null) {
      switch (endpoint) {
        case '/api/v1/usuarios/preferencias':
          await _submitPreferences(api);
          _setSubmitting(false);
          return;
        case '/api/v1/accessibility-requests':
          await _submitAccessibilityRequest(api, arguments);
          _setSubmitting(false);
          return;
        case '/api/v1/admin/backups':
          await _submitBackup(api, arguments);
          _setSubmitting(false);
          return;
        case '/api/v1/admin/system-config':
          await _submitSystemConfig(api, arguments);
          _setSubmitting(false);
          return;
      }
    }

    if (endpoint == '/api/v1/actions/login') {
      // Fluxo SDUI: submissão do formulário de login via ApiService.
      final email = ((_formValues['email'] as String?) ?? '').trim();
      final password = (_formValues['password'] as String?) ?? '';
      // Validação no cliente, com mensagem clara e anunciada, antes de
      // qualquer chamada ao servidor.
      if (email.isEmpty || password.isEmpty) {
        _showMessage(
          'Informe seu e-mail e sua senha para entrar.',
          assertive: true,
        );
        _focusLoginField(email: email.isEmpty);
        _setSubmitting(false);
        return;
      }
      if (!_looksLikeEmail(email)) {
        _showMessage(
          'Informe um e-mail válido, por exemplo nome@instituicao.br.',
          assertive: true,
        );
        _focusLoginField(email: true);
        _setSubmitting(false);
        return;
      }
      try {
        final result = await widget.apiService!.login(email, password);
        if (mounted) {
          if (result.ok) {
            _showMessage('Autenticação bem-sucedida.');
            // Navega para o dashboard autenticado com dados do usuário.
            _formValues.clear();
            await _navigateToDashboard(
              userName: result.userName ?? email.split('@').first,
              role: result.role,
            );
          } else {
            _showMessage(
              result.message ??
                  'E-mail ou senha incorretos. Confira e tente novamente.',
              assertive: true,
            );
            // Senha errada: foco direto no campo de senha (por tipo,
            // não pelo texto do rótulo), não no conteúdo da tela.
            _focusLoginField(email: false);
          }
        }
        _setSubmitting(false);
        return;
      } catch (error) {
        if (mounted) {
          // Credencial recusada é o caminho real de erro (o servidor
          // responde 401/403/423, não 200 com ok:false): mensagem
          // assertiva E foco de volta ao campo de senha, para corrigir
          // e tentar de novo sem recomeçar a navegação do topo da tela.
          _showMessage(
            _friendlyError(error, 'entrar na sua conta'),
            assertive: true,
          );
          _focusLoginField(email: false);
        }
        _setSubmitting(false);
        return;
      }
    }

    // Troca de senha (etapa 11): só os três campos de senha vão
    // para o servidor — nunca o formulário inteiro de preferências
    // junto — e os campos são limpos ao fim da tentativa, dê certo
    // ou não, para a senha não ficar morando no estado da tela.
    if (endpoint == '/api/v1/auth/change-password') {
      final current = (_formValues['currentPassword'] as String?) ?? '';
      final next = (_formValues['newPassword'] as String?) ?? '';
      final confirm = (_formValues['confirmPassword'] as String?) ?? '';
      void clearPasswordFields() {
        for (final key in const [
          'currentPassword',
          'newPassword',
          'confirmPassword',
        ]) {
          _formValues[key] = '';
          _initialFormValues[key] = '';
        }
        _data.update('form', Map<String, Object>.from(_formValues));
      }

      if (current.isEmpty || next.isEmpty || confirm.isEmpty) {
        _showMessage(
          'Informe a senha atual, a nova senha e a confirmação.',
          assertive: true,
        );
        _setSubmitting(false);
        return;
      }
      if (next != confirm) {
        _showMessage(
          'A confirmação não é igual à nova senha. '
          'Confira e tente de novo.',
          assertive: true,
        );
        _setSubmitting(false);
        return;
      }
      try {
        final message = await widget.repository.submitForm(endpoint, {
          'currentPassword': current,
          'newPassword': next,
          'confirmPassword': confirm,
        });
        if (mounted) {
          _markFormSaved();
          _showMessage(message, focusContent: true);
        }
      } catch (error) {
        if (mounted) {
          final message = error is RfwSubmitException
              ? error.message
              : error is ArgumentError
              ? 'Este envio não é permitido pelo aplicativo.'
              : _friendlyError(error, 'alterar a senha');
          _showMessage(message, assertive: true, focusContent: true);
        }
      } finally {
        clearPasswordFields();
        _setSubmitting(false);
      }
      return;
    }

    try {
      final message = await widget.repository.submitForm(endpoint, _formValues);
      if ((isRequestStatus || reviewAction != null) && mounted) {
        // Fila recarregada já com o novo estado antes do anúncio.
        await _loadScreen(isRefresh: true);
      }
      if (mounted) {
        _markFormSaved();
        _showMessage(message, focusContent: true);
      }
    } catch (error) {
      if (mounted) {
        final message = error is RfwSubmitException
            ? error.message
            : error is ArgumentError
            ? 'Este envio não é permitido pelo aplicativo.'
            : _friendlyError(error, 'enviar os dados');
        _showMessage(message, assertive: true, focusContent: true);
      }
    } finally {
      _setSubmitting(false);
    }
  }

  /// Confirmação da remoção de função: nomeia a função E o usuário
  /// (dos argumentos do botão da tela; tela em cache antiga, sem
  /// eles, cai no texto genérico), título como cabeçalho, efeito
  /// explicado em texto e Cancelar como ação focada ao abrir.
  Future<bool> _confirmRoleRemoval({
    String? userName,
    String? roleLabel,
  }) async {
    final user = (userName == null || userName.trim().isEmpty)
        ? 'este usuário'
        : userName.trim();
    final role = (roleLabel == null || roleLabel.trim().isEmpty)
        ? 'a função'
        : 'a função ${roleLabel.trim()}';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Semantics(
          header: true,
          headingLevel: 2,
          child: Text('Remover $role de $user?'),
        ),
        content: Text(
          'Você vai remover $role de $user. $user perderá o acesso '
          'correspondente a essa função. Você poderá adicionar a '
          'função de novo depois, se necessário.',
        ),
        actions: <Widget>[
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('Remover $role de $user'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  /// Confirmação da conclusão de revisão: nomeia material, decisão
  /// e justificativa, explica o efeito e abre com Cancelar focado
  /// (Enter acidental não conclui). Título/decisão vêm dos
  /// argumentos do botão da tela; sem eles (tela em cache antiga),
  /// a decisão sai do endpoint já validado.
  Future<bool> _confirmReviewConclusion({
    required ConcludeReviewAction action,
    required String? materialTitle,
    required String? decisionLabel,
    required String notes,
  }) async {
    final superseded = action.conclusion == ReviewConclusion.superada;
    final decision = (decisionLabel == null || decisionLabel.trim().isEmpty)
        ? switch (action.conclusion) {
            ReviewConclusion.aprovado => 'aprovar e publicar',
            ReviewConclusion.reprovado => 'reprovar',
            ReviewConclusion.correcaoSolicitada => 'solicitar correção de',
            ReviewConclusion.superada => 'encerrar como superada a revisão de',
          }
        : decisionLabel.trim();
    final material = (materialTitle == null || materialTitle.trim().isEmpty)
        ? 'este material'
        : '"${materialTitle.trim()}"';
    final consequence = switch (action.conclusion) {
      ReviewConclusion.aprovado => 'O material será publicado.',
      ReviewConclusion.reprovado =>
        'O material ficará reprovado e não será publicado.',
      ReviewConclusion.correcaoSolicitada =>
        'O material voltará para correção e não será publicado.',
      ReviewConclusion.superada =>
        'O material foi reprocessado durante a revisão: ele não '
            'será publicado nem reprovado e a versão nova voltará '
            'à fila, como processada, para ser revisada.',
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Semantics(
          header: true,
          headingLevel: 2,
          child: Text(
            superseded ? 'Encerrar revisão superada?' : 'Concluir revisão?',
          ),
        ),
        content: Text(
          'Você vai $decision $material.\n\n'
          '${superseded ? '' : 'Justificativa: "$notes"\n\n'}'
          '$consequence'
          '${superseded ? '' : ' Confira se a justificativa é deste material antes de confirmar.'}',
        ),
        actions: <Widget>[
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              superseded ? 'Encerrar revisão superada' : 'Confirmar conclusão',
            ),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  /// Iniciar/concluir revisão pelo cliente tipado. O alvo/decisão
  /// vêm da ação já validada contra a allowlist estrita; do
  /// formulário só sai a justificativa. Depois, a tela recarrega
  /// (fila -> em andamento -> histórico) antes do anúncio.
  Future<void> _submitReview(ApiService api, ReviewSubmitAction action) async {
    try {
      final review = switch (action) {
        StartReviewAction(:final materialVersionId) => await api.startReview(
          materialVersionId: materialVersionId,
        ),
        ConcludeReviewAction(:final reviewId, :final conclusion) =>
          await api.concludeReview(
            reviewId: reviewId,
            status: switch (conclusion) {
              ReviewConclusion.aprovado => ReviewConclusionStatus.aprovado,
              ReviewConclusion.reprovado => ReviewConclusionStatus.reprovado,
              ReviewConclusion.correcaoSolicitada =>
                ReviewConclusionStatus.correcaoSolicitada,
              ReviewConclusion.superada => ReviewConclusionStatus.superada,
            },
            notes: conclusion == ReviewConclusion.superada
                ? ''
                : ((_formValues['reviewNotes'] as String?) ?? '').trim(),
          ),
      };
      if (mounted) {
        await _loadScreen(isRefresh: true);
      }
      if (mounted) {
        _markFormSaved();
        _showMessage(
          review.message ??
              (action is StartReviewAction
                  ? 'Revisão iniciada. O material está em revisão.'
                  : 'Revisão concluída.'),
          focusContent: true,
        );
      }
    } catch (error) {
      if (mounted) {
        _showMessage(
          error is ArgumentError
              ? 'Informe a justificativa para aprovar, reprovar ou '
                    'solicitar correção.'
              : _friendlyError(
                  error,
                  action is StartReviewAction
                      ? 'iniciar a revisão'
                      : 'concluir a revisão',
                ),
          assertive: true,
          focusContent: true,
        );
      }
    }
  }

  Future<void> _submitPreferences(ApiService api) async {
    // O interruptor da tela emite fieldChanged {key: "highContrast",
    // value: bool}; o contrato da API é contrastMode 'high'/'normal'.
    // Derivar do interruptor (ou do estado já aplicado) em vez de ler
    // um 'contrastMode' que a tela nunca emite — era por isso que o
    // alto contraste sempre salvava como 'normal'.
    final highContrast = _formValues['highContrast'];
    final contrastMode = highContrast is bool
        ? (highContrast ? 'high' : 'normal')
        : (_formValues['contrastMode'] as String?) ?? _preferences.contrastMode;
    final dyslexia =
        (_formValues['dyslexiaFont'] as bool?) ?? _preferences.dyslexiaFont;
    final fontSize =
        (_formValues['fontSize'] as num?)?.toInt() ??
        _preferences.fontSize.toInt();
    final format =
        (_formValues['preferredDownloadFormat'] as String?) ??
        _preferences.preferredDownloadFormat;
    // A régua de leitura também é preferência persistida: vai no
    // submit (antes era descartada e voltava desligada ao reabrir).
    final readingRuler =
        (_formValues['readingRuler'] as bool?) ?? _preferences.readingRuler;
    try {
      await api.savePreferences(
        'current',
        ApiAccessibilityPreferences(
          contrastMode: contrastMode,
          fontSize: fontSize,
          dyslexiaFont: dyslexia,
          readingRuler: readingRuler,
          preferredDownloadFormat: format,
        ),
      );
      if (mounted) {
        _markFormSaved();
        _showMessage('Preferências salvas com sucesso.', focusContent: true);
      }
    } catch (error) {
      if (mounted) {
        _showMessage(
          _friendlyError(error, 'salvar as preferências'),
          assertive: true,
          focusContent: true,
        );
      }
    }
  }

  Future<void> _submitAccessibilityRequest(
    ApiService api,
    DynamicMap? arguments,
  ) async {
    final materialId =
        (arguments?['materialId'] as String?) ??
        (_formValues['materialId'] as String?) ??
        '';
    final requestType =
        (arguments?['requestType'] as String?) ??
        (_formValues['type'] as String?) ??
        '';
    final description =
        (arguments?['description'] as String?) ??
        (_formValues['description'] as String?) ??
        '';
    if (materialId.isEmpty || requestType.isEmpty || description.isEmpty) {
      if (mounted) {
        _showMessage(
          'Preencha todos os campos da solicitação.',
          assertive: true,
        );
        // Foco no primeiro campo vazio que existir na tela.
        if (!_formRegistry.focusFieldContaining('descri')) {
          _formRegistry.focusFieldContaining('tipo');
        }
      }
      return;
    }
    try {
      final result = await api.createAccessibilityRequest(
        materialId: materialId,
        requestType: requestType,
        description: description,
      );
      if (mounted) {
        if (result.success) _markFormSaved();
        _showMessage(
          result.success
              ? 'Solicitação de acessibilidade submetida.'
              : result.message,
          assertive: !result.success,
          focusContent: true,
        );
      }
    } catch (error) {
      if (mounted) {
        _showMessage(
          _friendlyError(error, 'enviar a solicitação'),
          assertive: true,
          focusContent: true,
        );
      }
    }
  }

  Future<void> _submitBackup(ApiService api, DynamicMap? arguments) async {
    final type = (arguments?['type'] as String?) ?? 'manual';
    final description = (arguments?['description'] as String?) ?? '';
    try {
      final result = await api.createBackup(
        type: type,
        description: description.isEmpty ? null : description,
      );
      if (mounted) {
        if (result.success) _markFormSaved();
        _showMessage(
          result.success ? 'Backup criado com sucesso.' : result.message,
          assertive: !result.success,
          focusContent: true,
        );
      }
    } catch (error) {
      if (mounted) {
        _showMessage(
          _friendlyError(error, 'criar o backup'),
          assertive: true,
          focusContent: true,
        );
      }
    }
  }

  Future<void> _submitSystemConfig(
    ApiService api,
    DynamicMap? arguments,
  ) async {
    final config = <String, dynamic>{};
    if (arguments != null) {
      for (final entry in arguments.entries) {
        if (entry.key != 'endpoint') {
          config[entry.key.toString()] = entry.value;
        }
      }
    }
    if (config.isEmpty) {
      for (final entry in _formValues.entries) {
        config[entry.key] = entry.value;
      }
    }
    try {
      final result = await api.updateSystemConfig(config);
      if (mounted) {
        if (result.success) _markFormSaved();
        _showMessage(
          result.success
              ? 'Configuração atualizada com sucesso.'
              : 'Falha ao atualizar configuração.',
          assertive: !result.success,
          focusContent: true,
        );
      }
    } catch (error) {
      if (mounted) {
        _showMessage(
          _friendlyError(error, 'atualizar a configuração'),
          assertive: true,
          focusContent: true,
        );
      }
    }
  }

  /// Pós-login: o painel vira a RAIZ da pilha. Antes era só
  /// `pushReplacement` do login, e a home de boas-vindas anônima
  /// continuava embaixo: um "voltar" (Alt+Seta, Esc ou botão voltar)
  /// no painel caía de novo no texto de boas-vindas + "Entrar na
  /// sua conta", como se o login não tivesse acontecido. Sair e
  /// voltar ao início continuam existindo como ações explícitas
  /// do próprio painel.
  Future<void> _navigateToDashboard({
    required String userName,
    required String role,
  }) async {
    await Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (_) => RfwScreenPage(
          screenId: 'dashboard',
          queryParams: <String, String>{'userName': userName, 'role': role},
          repository: widget.repository,
          apiService: widget.apiService,
          preferences: _preferences,
          onPreferencesChanged: _applyPreferences,
        ),
      ),
      (route) => false,
    );
  }

  /// Aplica uma mudança de preferência em tempo real e repassa ao app.
  void _applyPreferences(AccessibilityPreferences next) {
    // A tela intermediária pode já ter sido descartada (ex.: home
    // removida da pilha no pós-login): mesmo assim a mudança precisa
    // chegar ao app, senão contraste/fonte não aplicam e o setState
    // em State descartado lança exceção a cada switch.
    if (mounted && next != _preferences) {
      setState(() => _preferences = next);
    }
    widget.onPreferencesChanged?.call(next);
  }

  /// Preferências de acessibilidade acessíveis em TODA tela: antes do
  /// login, no dashboard e nas telas profundas autenticadas (onde o
  /// conteúdo SDUI nem sempre traz o caminho até a tela de
  /// preferências). O botão rotulado fica acima do conteúdo, na
  /// mesma posição em qualquer tela (consistência, WCAG 3.2.3).

  /// "Sair da conta" na AppBar sempre que há sessão (menos na própria
  /// tela de login): sair não pode exigir voltar ao dashboard.
  bool get _showLogoutAction => _hasSession && widget.screenId != 'login';

  /// Altura da AppBar para o título INTEIRO, quebrando linha: mede o
  /// título com a fonte/escala reais na largura que sobra (menos botão
  /// voltar e ações) em vez de cortar com ellipsis a 200% de fonte.
  double _appBarHeight(String title) {
    final theme = Theme.of(context);
    final style =
        theme.appBarTheme.titleTextStyle ??
        theme.textTheme.titleLarge ??
        const TextStyle(fontSize: 20);
    final actionCount = _showLogoutAction ? 3 : 2;
    // Sem seta de voltar na barra (automaticallyImplyLeading: false):
    // a largura do título não reserva espaço para ela.
    var availableWidth =
        MediaQuery.sizeOf(context).width - actionCount * 48 - 32;
    if (availableWidth < 96) availableWidth = 96;
    final painter = TextPainter(
      text: TextSpan(text: title, style: style),
      textDirection: Directionality.of(context),
      // O AppBar limita o scaler do título a 1,34x (spec Material);
      // medir com o scaler cheio (2x) estimava uma barra de 488px
      // num título real de 185px e espremia o corpo da tela até
      // transbordar.
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.34),
    )..layout(maxWidth: availableWidth);
    final needed = painter.height + 24;
    painter.dispose();
    return needed < 56 ? 56 : needed;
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
    // gesto de voltar). Ver _onPopInvoked.
    return PopScope(
      canPop: _allowPop || !_formIsDirty,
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

  /// Skip link: PRIMEIRA parada de Tab da tela (ordem 0, antes da AppBar).
  /// É um botão de verdade; oculto só visualmente até o foco, quando vira
  /// alvo real de 48px na hora, sem animação (respeita reduzir movimento).
  Widget _buildSkipLink() {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: ClipRect(
        child: SizedBox(
          height: _skipLinkFocused ? 56 : 1,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: ElevatedButton(
              focusNode: _skipLinkFocusNode,
              onFocusChange: (focused) =>
                  setState(() => _skipLinkFocused = focused),
              onPressed: _focusMainContent,
              style: ButtonStyle(
                minimumSize: const WidgetStatePropertyAll<Size>(Size(88, 48)),
                backgroundColor: WidgetStatePropertyAll<Color>(scheme.primary),
                foregroundColor: WidgetStatePropertyAll<Color>(
                  scheme.onPrimary,
                ),
                side: WidgetStateProperty.resolveWith<BorderSide?>((states) {
                  if (states.contains(WidgetState.focused)) {
                    return BorderSide(color: scheme.onPrimary, width: 3);
                  }
                  return null;
                }),
              ),
              child: const Text(
                'Ir para o conteúdo principal',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Acesso visível e rotulado às preferências, em qualquer tela.
  Widget _buildPreferencesBar() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: OutlinedButton.icon(
          focusNode: _preferencesButtonFocusNode,
          onPressed: _showAccessibilityPreferences,
          icon: const ExcludeSemantics(child: Icon(Icons.accessibility_new)),
          label: const Text('Preferências de acessibilidade'),
        ),
      ),
    );
  }

  /// "Esqueci minha senha" no login, consistente com a web: lá é um
  /// link para a página que explica que não há recuperação automática
  /// por e-mail e que a administração/coordenação redefine. No app,
  /// o mesmo texto num diálogo (sem inventar fluxo de e-mail que o
  /// servidor não tem). Fica abaixo do formulário, como na web.
  Widget _buildForgotPasswordBar() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: TextButton(
          focusNode: _forgotPasswordFocusNode,
          onPressed: _showForgotPassword,
          child: const Text('Esqueci minha senha'),
        ),
      ),
    );
  }

  Future<void> _showForgotPassword() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Semantics(
          header: true,
          headingLevel: 2,
          child: const Text('Esqueci minha senha'),
        ),
        content: const SingleChildScrollView(
          child: Text(
            'A Acessília ainda não tem recuperação de senha automática '
            'por e-mail. Para redefinir a sua senha, peça ajuda à '
            'administração do sistema ou à coordenação do seu curso, '
            'informando o seu e-mail institucional. Depois da '
            'redefinição, você recebe uma senha temporária, entra '
            'normalmente e troca a senha em Preferências de '
            'Acessibilidade, na seção Senha.',
          ),
        ),
        actions: <Widget>[
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
    // Foco de volta ao link que abriu o diálogo.
    if (mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _forgotPasswordFocusNode.context != null) {
          _forgotPasswordFocusNode.requestFocus();
        }
      });
    }
  }

  /// Diálogo local de preferências (vale pré-login e offline): contraste,
  /// fonte para dislexia, tamanho da fonte com rótulo ao vivo e régua.
  /// Aplica na hora e persiste no aparelho via callback do app.
  Future<void> _showAccessibilityPreferences() async {
    var prefs = _preferences;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            void update(AccessibilityPreferences next) {
              prefs = next;
              setDialogState(() {});
              _applyPreferences(next);
            }

            final scheme = Theme.of(context).colorScheme;
            Widget switchTile({
              required String title,
              required String subtitle,
              required bool value,
              required ValueChanged<bool> onChanged,
              bool autofocus = false,
            }) {
              // Mesmo padrão do AccessibleSwitchTile: UM nó semântico
              // com título, subtítulo, estado ligado/desligado e ação
              // de toque, com o foco de teclado do tile religado
              // nele (AcessiliaFocusLinkedControl com toggled). O
              // SwitchListTile cru deixava um segundo nó focável sem
              // nome (o Switch interno, que não funde); e sem religar
              // o foco, autofocus/Tab pousavam no tile excluído e o
              // leitor ficava silencioso no switch focado (etapa F).
              return AcessiliaFocusLinkedControl(
                label: '$title\n$subtitle',
                hint: null,
                headingLevel: null,
                enabled: true,
                liveRegion: false,
                selected: null,
                isButton: false,
                toggled: value,
                onTap: () => onChanged(!value),
                buildControl: (focusNode) => VisibleFocusOutline(
                  borderRadius: BorderRadius.circular(8),
                  child: SwitchListTile(
                    focusNode: focusNode,
                    autofocus: autofocus,
                    title: Text(title),
                    subtitle: Text(subtitle),
                    value: value,
                    onChanged: onChanged,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    overlayColor: WidgetStateProperty.resolveWith<Color?>((
                      states,
                    ) {
                      if (states.contains(WidgetState.focused)) {
                        return scheme.primary.withValues(alpha: 0.22);
                      }
                      return null;
                    }),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              );
            }

            return AlertDialog(
              // H2: o H1 da tela é o título na AppBar. Semantics não
              // é const (só Semantics.fromProperties é).
              title: Semantics(
                header: true,
                headingLevel: 2,
                child: const Text('Preferências de acessibilidade'),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'Valem já nesta tela e ficam salvas neste '
                      'aparelho.',
                    ),
                    const SizedBox(height: 16),
                    switchTile(
                      autofocus: true,
                      title: 'Alto contraste',
                      subtitle: 'Aumenta o contraste das cores',
                      value: prefs.highContrast,
                      onChanged: (value) => update(
                        prefs.copyWith(
                          highContrast: value,
                          contrastMode: value ? 'high' : 'normal',
                        ),
                      ),
                    ),
                    switchTile(
                      title: 'Fonte para dislexia',
                      subtitle: 'Usa a fonte OpenDyslexic',
                      value: prefs.dyslexiaFont,
                      onChanged: (value) =>
                          update(prefs.copyWith(dyslexiaFont: value)),
                    ),
                    switchTile(
                      title: 'Régua de leitura',
                      subtitle:
                          'Linha guia para focar na linha atual '
                          '(Alt+R mostra ou esconde)',
                      value: prefs.readingRuler,
                      onChanged: (value) =>
                          update(prefs.copyWith(readingRuler: value)),
                    ),
                    switchTile(
                      title: 'Atalhos de teclado',
                      subtitle:
                          'F5 recarrega, F1 e Alt+H mostram a ajuda, '
                          'Alt+1 vai ao conteúdo e Alt+R controla a '
                          'régua. Desligue se essas teclas conflitam '
                          'com outro software que você usa; as ações '
                          'continuam nos botões da tela.',
                      value: prefs.keyboardShortcutsEnabled,
                      onChanged: (value) => update(
                        prefs.copyWith(keyboardShortcutsEnabled: value),
                      ),
                    ),
                    const SizedBox(height: 16),
                    ExcludeSemantics(
                      child: Text(
                        'Tamanho da fonte: ${prefs.fontSize.round()}px',
                        style: Theme.of(context).textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    // Nome no próprio Slider (padrão _AccessibleSlider):
                    // Semantics(label:) em volta criava um nó de texto
                    // solto ao lado de um slider só com o valor, sem
                    // nome. "Nome: valor" no label + valor formatado no
                    // semanticFormatterCallback anunciam nome, papel de
                    // slider e valor num nó só.
                    VisibleFocusOutline(
                      borderRadius: BorderRadius.circular(8),
                      child: Slider(
                        value: prefs.fontSize,
                        min: 12,
                        max: 28,
                        divisions: 16,
                        label: 'Tamanho da fonte: ${prefs.fontSize.round()}px',
                        semanticFormatterCallback: (value) =>
                            '${value.round()}px',
                        onChanged: (value) =>
                            update(prefs.copyWith(fontSize: value)),
                      ),
                    ),
                  ],
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Fechar'),
                ),
              ],
            );
          },
        );
      },
    );
    // Ao fechar, foco de volta ao botão que abriu o diálogo (retoma a
    // navegação de onde a pessoa estava) e anúncio do retorno. Pós-frame:
    // durante a animação de saída o escopo do diálogo ainda detém o foco.
    if (mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_preferencesButtonFocusNode.context != null) {
          _preferencesButtonFocusNode.requestFocus();
        }
        _announce('Preferências de acessibilidade fechadas.');
      });
    }
  }

  /// Estado centrado que ROLA quando a fonte é grande (reflow): nada é
  /// cortado em fonte ampliada nem em janela baixa.
  Widget _scrollableCenter(Widget child) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: constraints.maxHeight.isFinite
                  ? constraints.maxHeight
                  : 0,
            ),
            child: Center(
              child: Padding(padding: const EdgeInsets.all(24), child: child),
            ),
          ),
        );
      },
    );
  }

  /// Botão "Voltar" com texto dos estados do cliente (loading/erro):
  /// sem seta na barra, tela empilhada não pode ficar sem saída.
  /// Na raiz (sem para onde voltar) ele não aparece.
  Widget? _clientBackButton() {
    if (!(ModalRoute.of(context)?.canPop ?? false)) return null;
    return OutlinedButton(
      onPressed: () => unawaited(_requestBack()),
      child: const Text('Voltar'),
    );
  }

  Widget _buildBody(RfwScreenData? screen) {
    if (_isLoading) {
      final backButton = _clientBackButton();
      // Anunciado uma vez só: o rótulo vive no indicador e o texto
      // visível sai da árvore de semântica.
      return _scrollableCenter(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const CircularProgressIndicator(
              semanticsLabel: 'Carregando a tela',
            ),
            const SizedBox(height: 16),
            const ExcludeSemantics(child: Text('Carregando a tela…')),
            if (backButton != null) ...<Widget>[
              const SizedBox(height: 24),
              backButton,
            ],
          ],
        ),
      );
    }

    if (_error != null || screen == null) {
      return _scrollableCenter(
        Focus(
          focusNode: _errorFocusNode,
          skipTraversal: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const ExcludeSemantics(child: Icon(Icons.cloud_off, size: 48)),
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                header: true,
                // H2: não duplicar o H1 do título na AppBar.
                headingLevel: 2,
                child: Text(
                  _error == null
                      ? 'Erro ao carregar a tela.'
                      : 'Não foi possível carregar a tela. Verifique a '
                            'conexão e tente novamente.',
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () => _loadScreen(isRefresh: true),
                icon: const ExcludeSemantics(child: Icon(Icons.refresh)),
                label: const Text('Tentar novamente'),
              ),
              if (_clientBackButton() != null) ...<Widget>[
                const SizedBox(height: 12),
                _clientBackButton()!,
              ],
            ],
          ),
        ),
      );
    }

    final showBanner =
        (_result?.isFromCache ?? false) ||
        (_result?.isOfflineFallback ?? false);

    // Contrato SDUI: a raiz de TODA tela rola sozinha (ListView no
    // servidor, inclusive home/details e o fallback offline do
    // cliente). Envolver a tela num SingleChildScrollView do cliente
    // quebrava home/details com "Vertical viewport was given
    // unbounded height" (ListView dentro de rolagem) e gerava
    // milhares de exceções de layout por teste.
    final Widget remote = Form(
      key: _formKey,
      autovalidateMode: _formAttempted
          ? AutovalidateMode.onUserInteraction
          : AutovalidateMode.disabled,
      child: AcessiliaFormScope(
        registry: _formRegistry,
        onSubmitRequested: _submitRequestedFromField,
        child: AcessiliaBusyScope(
          busyKeys: <String>{
            ?_submittingBusyKey,
            ?_generatingBusyKey,
            ?_downloadingBusyKey,
          },
          child: RemoteWidget(
            runtime: _runtime,
            data: _data,
            widget: const FullyQualifiedWidgetName(_mainName, 'root'),
            onEvent: _handleEvent,
          ),
        ),
      ),
    );

    return Column(
      children: <Widget>[
        if (showBanner) _buildOfflineBanner(),
        if (_isSubmitting)
          const LinearProgressIndicator(semanticsLabel: 'Enviando dados'),
        if (_isGeneratingAudio)
          const LinearProgressIndicator(semanticsLabel: 'Gerando áudio'),
        if (_isDownloading)
          const LinearProgressIndicator(semanticsLabel: 'Baixando arquivo'),
        if (_audioError != null) _buildAudioError(),
        if (_lastAudioBytes != null) _buildAudioPlayer(),
        Expanded(
          child: Focus(
            focusNode: _contentFocusNode,
            // Fora da ordem de Tab: só recebe foco pelo skip link/Alt+1
            // ou ao trocar de tela; o próximo Tab vai ao primeiro
            // elemento interativo do conteúdo.
            skipTraversal: true,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: _contentFocused
                    ? Border.all(
                        color: Theme.of(context).colorScheme.primary,
                        width: 3,
                      )
                    : null,
              ),
              child: remote,
            ),
          ),
        ),
      ],
    );
  }

  /// Aviso de cache/offline que quebra linha com fonte grande (Wrap em
  /// vez da linha fixa do MaterialBanner) e é região viva.
  Widget _buildOfflineBanner() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: scheme.secondaryContainer,
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: <Widget>[
          Semantics(
            liveRegion: true,
            child: Text(
              _result!.isFromCache
                  ? 'Sem conexão. Mostrando a última versão desta tela '
                        'guardada neste aparelho.'
                  : 'Sem conexão no momento. Verifique sua internet.',
              style: TextStyle(color: scheme.onSecondaryContainer),
            ),
          ),
          TextButton(
            onPressed: () => _loadScreen(isRefresh: true),
            child: const Text('Reconectar'),
          ),
        ],
      ),
    );
  }

  /// Erro de TTS/áudio na tela, com tentar de novo (foco vai para ele).
  Widget _buildAudioError() {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Card(
        color: scheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Semantics(
                liveRegion: true,
                child: Text(
                  _audioError!,
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
              ),
              const SizedBox(height: 12),
              Semantics(
                enabled: !_isGeneratingAudio,
                focusable: _isGeneratingAudio ? true : null,
                hint: _isGeneratingAudio ? 'Carregando, aguarde' : null,
                liveRegion: _isGeneratingAudio,
                child: ElevatedButton.icon(
                  focusNode: _audioRetryFocusNode,
                  // Guarda anuncia; null tiraria o foco.
                  onPressed: _retryAudio,
                  icon: const ExcludeSemantics(child: Icon(Icons.refresh)),
                  label: const Text('Tentar gerar o áudio novamente'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatAudioTime(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  String get _speedLabel =>
      '${_playbackSpeed.toStringAsFixed(2).replaceAll('.', ',')}x';

  Widget _buildAudioPlayer() {
    final actionLabel = _isPlaying ? 'Pausar áudio' : 'Ouvir áudio';
    final duration = _audioPlayer.duration;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const ExcludeSemantics(child: Icon(Icons.audiotrack)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text('Áudio do texto disponível'),
                        Text(
                          _isPlaying
                              ? 'Reproduzindo agora. Pausar mantém a '
                                    'posição; ouvir de novo continua '
                                    'de onde parou.'
                              : 'Use os controles para ouvir, voltar, '
                                    'avançar e ajustar a velocidade.',
                        ),
                      ],
                    ),
                  ),
                  // Um nó nomeado (label, não só tooltip — Etapa
                  // 7/AT-SPI), aria-disabled focável enquanto
                  // carrega: a guarda anuncia, o foco não some.
                  AcessiliaFocusLinkedControl(
                    label: _audioControlBusy
                        ? 'Carregando o áudio, aguarde'
                        : actionLabel,
                    hint: _audioControlBusy ? 'Carregando, aguarde' : null,
                    headingLevel: null,
                    enabled: !_audioControlBusy,
                    liveRegion: _audioControlBusy,
                    selected: null,
                    focusableWhenDisabled: true,
                    focusNode: _audioPlayFocusNode,
                    onTap: _togglePlayback,
                    buildControl: (FocusNode fn) => IconButton(
                      focusNode: fn,
                      tooltip: _audioControlBusy
                          ? 'Carregando o áudio, aguarde'
                          : actionLabel,
                      icon: ExcludeSemantics(
                        child: Icon(
                          _isPlaying ? Icons.pause_circle : Icons.play_circle,
                        ),
                      ),
                      iconSize: 32,
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onPressed: _togglePlayback,
                    ),
                  ),
                ],
              ),
              // Posição/duração e busca: o slider anuncia o tempo em
              // texto (não só a posição visual) e busca ao soltar.
              StreamBuilder<Duration>(
                stream: _audioPlayer.positionStream,
                initialData: _audioPlayer.position,
                builder: (context, snapshot) {
                  final position = snapshot.data ?? Duration.zero;
                  final total = duration ?? Duration.zero;
                  final maxSeconds = total.inMilliseconds / 1000.0;
                  final valueSeconds = maxSeconds <= 0
                      ? 0.0
                      : (_seekDragSeconds ?? position.inMilliseconds / 1000.0)
                            .clamp(0.0, maxSeconds);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      ExcludeSemantics(
                        child: Text(
                          'Posição: ${_formatAudioTime(position)} de '
                          '${_formatAudioTime(total)}',
                        ),
                      ),
                      // Nome no próprio Slider (padrão
                      // _AccessibleSlider): Semantics(label:) em volta
                      // criava um nó de texto solto ao lado de um
                      // slider sem nome. O label carrega posição (a do
                      // arrasto, quando arrastando) e duração; o valor
                      // formatado repete "posição de duração".
                      VisibleFocusOutline(
                        borderRadius: BorderRadius.circular(8),
                        child: Slider(
                          value: valueSeconds,
                          min: 0,
                          max: maxSeconds <= 0 ? 1 : maxSeconds,
                          label:
                              'Posição do áudio: '
                              '${_formatAudioTime(Duration(milliseconds: (valueSeconds * 1000).round()))} '
                              'de ${_formatAudioTime(total)}',
                          semanticFormatterCallback: (value) {
                            final at = Duration(
                              milliseconds: (value * 1000).round(),
                            );
                            return '${_formatAudioTime(at)} de '
                                '${_formatAudioTime(total)}';
                          },
                          onChanged: maxSeconds <= 0
                              ? null
                              : (value) =>
                                    setState(() => _seekDragSeconds = value),
                          onChangeEnd: maxSeconds <= 0
                              ? null
                              : (value) {
                                  setState(() => _seekDragSeconds = null);
                                  _seekAudio(
                                    Duration(
                                      milliseconds: (value * 1000).round(),
                                    ),
                                  );
                                },
                        ),
                      ),
                    ],
                  );
                },
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  OutlinedButton.icon(
                    onPressed: () => _seekAudioBy(const Duration(seconds: -10)),
                    icon: const ExcludeSemantics(child: Icon(Icons.replay_10)),
                    label: const Text('Voltar 10 segundos'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _seekAudioBy(const Duration(seconds: 10)),
                    icon: const ExcludeSemantics(child: Icon(Icons.forward_10)),
                    label: const Text('Avançar 10 segundos'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _cyclePlaybackSpeed,
                    icon: const ExcludeSemantics(child: Icon(Icons.speed)),
                    label: Text('Velocidade: $_speedLabel'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _seekAudio(Duration.zero),
                    icon: const ExcludeSemantics(
                      child: Icon(Icons.restart_alt),
                    ),
                    label: const Text('Ouvir do começo'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Carrega a fonte só quando o áudio é novo. Retomar depois de
  /// pausar usa o mesmo player/fonte e continua da posição atual;
  /// se a leitura já terminou, volta ao começo antes de tocar.
  Future<bool> _ensureAudioLoaded() async {
    final bytes = _lastAudioBytes;
    if (bytes == null) return false;
    if (identical(_loadedAudioBytes, bytes) &&
        _audioPlayer.processingState != ProcessingState.idle) {
      if (_audioPlayer.processingState == ProcessingState.completed) {
        await _audioPlayer.seek(Duration.zero);
      }
      return true;
    }
    // Data URI quebra no media_kit/libmpv (Linux/Windows): vira
    // caminho de arquivo inexistente. O helper grava temporário.
    final uri = await audioSourceUriForWavBytes(bytes);
    try {
      await _audioPlayer.setAudioSource(AudioSource.uri(uri));
      await _audioPlayer.setSpeed(_playbackSpeed);
    } catch (_) {
      await deleteAudioSourceUri(uri);
      rethrow;
    }
    final previousUri = _loadedAudioUri;
    _loadedAudioBytes = bytes;
    _loadedAudioUri = uri;
    if (previousUri != uri) unawaited(deleteAudioSourceUri(previousUri));
    return true;
  }

  Future<void> _togglePlayback() async {
    // Trava: toques repetidos durante carregar/pausar/retomar não
    // alternam duas vezes — e a guarda anuncia, não é silêncio.
    if (_audioControlBusy) {
      _announce('Aguarde a operação de áudio terminar.');
      return;
    }
    if (_lastAudioBytes == null) return;
    _setAudioControlBusy(true);
    try {
      if (_audioPlayer.playing &&
          _audioPlayer.processingState != ProcessingState.completed) {
        await _audioPlayer.pause();
        if (mounted) setState(() => _isPlaying = false);
        return;
      }
      if (!await _ensureAudioLoaded()) return;
      // play() só completa ao pausar/terminar: não aguardar, senão a
      // trava ficaria fechada durante toda a reprodução.
      unawaited(
        _audioPlayer.play().catchError((Object error) {
          if (mounted) {
            setState(() => _isPlaying = false);
            _setAudioError(_friendlyError(error, 'reproduzir o áudio'));
          }
        }),
      );
      if (mounted) setState(() => _isPlaying = true);
    } catch (error) {
      if (mounted) {
        _setAudioError(_friendlyError(error, 'reproduzir o áudio'));
      }
    } finally {
      _setAudioControlBusy(false);
    }
  }

  Future<void> _seekAudio(Duration target) async {
    if (_audioControlBusy) {
      _announce('Aguarde a operação de áudio terminar.');
      return;
    }
    if (_lastAudioBytes == null) return;
    _setAudioControlBusy(true);
    try {
      if (!await _ensureAudioLoaded()) return;
      final total = _audioPlayer.duration;
      var clamped = target < Duration.zero ? Duration.zero : target;
      if (total != null && clamped > total) clamped = total;
      await _audioPlayer.seek(clamped);
      if (mounted) setState(() {});
      _announce('Posição do áudio: ${_formatAudioTime(clamped)}');
    } catch (error) {
      if (mounted) {
        _setAudioError(_friendlyError(error, 'mover a posição do áudio'));
      }
    } finally {
      _setAudioControlBusy(false);
    }
  }

  Future<void> _seekAudioBy(Duration delta) =>
      _seekAudio(_audioPlayer.position + delta);

  Future<void> _cyclePlaybackSpeed() async {
    if (_audioControlBusy) {
      _announce('Aguarde a operação de áudio terminar.');
      return;
    }
    const speeds = <double>[0.75, 1.0, 1.25, 1.5, 2.0];
    final index = speeds.indexOf(_playbackSpeed);
    final next = speeds[(index + 1) % speeds.length];
    _setAudioControlBusy(true);
    try {
      await _audioPlayer.setSpeed(next);
      if (!mounted) return;
      setState(() => _playbackSpeed = next);
      _announce('Velocidade do áudio: $_speedLabel');
    } catch (error) {
      if (mounted) {
        _setAudioError(_friendlyError(error, 'ajustar a velocidade'));
      }
    } finally {
      _setAudioControlBusy(false);
    }
  }
}

bool _looksLikeEmail(String text) {
  final at = text.indexOf('@');
  return at > 0 &&
      at < text.length - 1 &&
      text.indexOf('.', at) > at + 1 &&
      !text.contains(' ');
}

/// Mensagem exibida (SnackBar) com tempo realmente operável por
/// teclado e leitor de tela.
///
/// O SnackBar cru punha a ação "Manter" no fim da ordem de Tab —
/// atrás do conteúdo inteiro (listas de até 200 itens) — e expirava
/// em 6–10s: inalcançável para quem navega por Tab/leitor. Aqui:
///
/// * mensagem importante é persistente até fechar (botão "Fechar
///   mensagem" ou Esc);
/// * mensagem comum dura [timedDuration] e o botão "Manter mensagem"
///   cancela o prazo SEM reexibir o SnackBar — reexibir reanunciaria
///   o texto pela região viva (leitura duplicada);
/// * Alt+M move o foco direto aos botões da mensagem, de qualquer
///   ponto da tela, e fechar devolve o foco a onde a pessoa estava;
/// * o texto é anunciado uma vez só, pela região viva do conteúdo.
///
/// O estado é estático porque a mensagem vive no ScaffoldMessenger
/// do app e sobrevive à troca de tela (ex.: "Autenticação
/// bem-sucedida" continua no painel): Esc/Alt+M precisam funcionar
/// na tela nova, cujo State não foi quem mostrou a mensagem. Só há
/// uma mensagem por vez; mostrar outra substitui a anterior.
///
/// Navegação: ao trocar de Scaffold o ScaffoldMessenger MOVE o
/// SnackBar — o conteúdo antigo é descartado e um novo nasce no
/// Scaffold da tela nova. O descarte NÃO pode zerar o estado (era o
/// bug: Fechar/Esc/Alt+M/expiração mortos na tela nova e mensagem
/// persistente presa para sempre). Por isso o conteúdo se
/// re-registra ao nascer ([_contentMounted]): messenger, prazo
/// restante, "mantida" e fallback da tela atual voltam a valer. O
/// token da instância montada impede que o descarte do conteúdo
/// ANTIGO (que pode acontecer depois de o novo já ter nascido)
/// apague o registro do novo.
class _MessageBar {
  _MessageBar._();

  /// Prazo da mensagem comum: tempo de ouvir o anúncio, decidir e
  /// alcançar "Manter mensagem" (Alt+M + Enter), sem pressa.
  static const Duration timedDuration = Duration(seconds: 20);

  static int _generation = 0;

  /// Geração dispensada de propósito (Fechar/Esc/expiração): um
  /// conteúdo dessa geração que (re)nasça durante a animação de
  /// saída não ressuscita a mensagem.
  static int _dismissedGeneration = 0;
  static Timer? _timer;
  static ScaffoldMessengerState? _messenger;

  /// Mensagem no ar (mostrada e não dispensada). Falso enquanto o
  /// conteúdo está entre Scaffolds (descartado, ainda não renascido)
  /// e depois do descarte definitivo da árvore.
  static bool _active = false;
  static bool _kept = false;
  static FocusNode? _returnFocus;

  /// Instância do conteúdo atualmente montada (token): só o descarte
  /// DELA limpa o registro; o descarte da instância anterior, movida
  /// para outro Scaffold, é ignorado.
  static Object? _mountedContent;

  /// Prazo absoluto da mensagem comum e, enquanto o conteúdo está
  /// fora da árvore (troca de Scaffold), o tempo que restava: a
  /// troca de tela não reinicia nem consome o prazo da pessoa.
  static DateTime? _expiresAt;
  static Duration? _remainingWhileUnmounted;

  /// Conteúdo da tela ATUAL (registrado a cada build da página que é
  /// a rota atual): destino do foco ao fechar/expirar/substituir
  /// quando não há [_returnFocus] válido nesta tela — ou seja,
  /// quando a pessoa chegou aos botões por Tab, não pelo Alt+M, ou
  /// quando a mensagem atravessou uma navegação. Sem isto o botão
  /// focado saía da árvore e o foco caía no início da ordem de Tab
  /// (skip link), longe de onde a pessoa estava — ou tentava voltar
  /// para uma tela já descartada (login após entrar no painel).
  static FocusNode? _currentPageFallback;
  static FocusNode? _fallbackFocus;

  /// Nós de foco dos botões da mensagem (um de cada, reutilizados:
  /// só existe uma mensagem por vez). Vivem pelo tempo do app, como
  /// o próprio ScaffoldMessenger.
  static final FocusNode keepFocusNode = FocusNode(
    debugLabel: 'manter-mensagem',
  );
  static final FocusNode closeFocusNode = FocusNode(
    debugLabel: 'fechar-mensagem',
  );

  static bool get isVisible => _active;

  /// Página que virou a rota atual: o fallback passa a ser o
  /// conteúdo dela, inclusive para uma mensagem que já estava no ar
  /// vinda da tela anterior.
  static void _registerCurrentPage(FocusNode contentFocus) {
    _currentPageFallback = contentFocus;
    if (_active) _fallbackFocus = contentFocus;
  }

  static void _unregisterPage(FocusNode contentFocus) {
    if (_currentPageFallback == contentFocus) _currentPageFallback = null;
    if (_fallbackFocus == contentFocus) _fallbackFocus = null;
    if (_returnFocus == contentFocus) _returnFocus = null;
  }

  /// Nó utilizável como destino de foco NESTA tela: montado e na
  /// rota atual (um nó da tela anterior, ainda na pilha, não pode
  /// receber o foco por baixo da tela nova).
  static bool _usableFocus(FocusNode? node) {
    final context = node?.context;
    if (node == null || context == null) return false;
    return ModalRoute.of(context)?.isCurrent ?? true;
  }

  static void show(
    BuildContext context,
    String message, {
    required bool persistent,
    required bool shortcutsEnabled,
    required FocusNode fallbackFocus,
  }) {
    final messenger = ScaffoldMessenger.of(context);
    // Substituir com o foco nos botões da mensagem antiga: o botão
    // focado pode nem existir na nova (Manter some numa persistente)
    // e o foco cairia no início da ordem de Tab. Guarda para onde
    // devolver — de onde veio o Alt+M, se houve e ainda vale nesta
    // tela, senão o conteúdo — e devolve depois do frame, já com a
    // mensagem nova na árvore.
    final primary = FocusManager.instance.primaryFocus;
    final focusInMessage =
        _active && (primary == keepFocusNode || primary == closeFocusNode);
    final restoreFocus = focusInMessage
        ? (_usableFocus(_returnFocus) ? _returnFocus : fallbackFocus)
        : null;
    _timer?.cancel();
    _timer = null;
    _generation++;
    final generation = _generation;
    _messenger = messenger;
    _active = true;
    _kept = persistent;
    _returnFocus = null;
    _fallbackFocus = fallbackFocus;
    _remainingWhileUnmounted = null;
    _expiresAt = persistent ? null : DateTime.now().add(timedDuration);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        // Persistente de verdade: quem fecha é a pessoa (botão/Esc)
        // ou o timer próprio abaixo, nunca o prazo interno — com
        // `persist: true` o timer interno do SnackBar dispara e não
        // esconde nada.
        persist: true,
        duration: timedDuration,
        showCloseIcon: false,
        content: _MessageBarContent(
          key: ValueKey<int>(generation),
          message: message,
          persistent: persistent,
          shortcutsEnabled: shortcutsEnabled,
          generation: generation,
        ),
      ),
    );
    if (!persistent) _startTimer(generation, timedDuration);
    if (restoreFocus != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (generation != _generation || !_active) return;
        final target = _usableFocus(restoreFocus)
            ? restoreFocus
            : fallbackFocus;
        if (_usableFocus(target)) target.requestFocus();
      });
    }
  }

  static void _startTimer(int generation, Duration duration) {
    _timer?.cancel();
    _timer = Timer(duration, () {
      if (generation == _generation) dismiss();
    });
  }

  /// O conteúdo (re)nasceu num Scaffold — primeira exibição ou
  /// mudança de tela: re-registra messenger/fallback/prazo para
  /// Fechar, Esc, Alt+M e expiração voltarem a funcionar na tela
  /// nova. Devolve se a mensagem já estava "mantida" (persistente
  /// ou Manter já usado antes da navegação), para o botão Manter
  /// não reaparecer numa mensagem já mantida.
  static bool _contentMounted(
    BuildContext context,
    int generation,
    Object token, {
    required bool persistent,
  }) {
    if (generation != _generation) return persistent;
    _mountedContent = token;
    if (generation == _dismissedGeneration) return _kept;
    _active = true;
    _messenger = ScaffoldMessenger.of(context);
    // Fallback é o conteúdo da tela atual, não o da tela que mostrou
    // a mensagem; retorno de foco de outra tela não vale mais.
    if (_usableFocus(_currentPageFallback)) {
      _fallbackFocus = _currentPageFallback;
    } else if (!_usableFocus(_fallbackFocus)) {
      _fallbackFocus = null;
    }
    if (!_usableFocus(_returnFocus)) _returnFocus = null;
    // Prazo: se o timer morreu no descarte do conteúdo anterior,
    // retoma do tempo que restava (sem reiniciar os 20s).
    if (!_kept && _timer == null) {
      final remaining =
          _remainingWhileUnmounted ??
          _expiresAt?.difference(DateTime.now()) ??
          timedDuration;
      final duration = remaining.isNegative ? Duration.zero : remaining;
      _remainingWhileUnmounted = null;
      _expiresAt = DateTime.now().add(duration);
      _startTimer(generation, duration);
    }
    return _kept;
  }

  /// O conteúdo saiu da árvore. Se outra instância já nasceu no
  /// Scaffold novo, este descarte é o da instância antiga e não toca
  /// em nada. Se é a instância registrada, a mensagem fica suspensa
  /// (timer cancelado guardando o restante, para não vazar nem
  /// disparar sem tela) até renascer em outro Scaffold — ou para
  /// sempre, se a árvore foi descartada de vez.
  static void _contentDisposed(int generation, Object token) {
    if (generation != _generation || token != _mountedContent) return;
    _mountedContent = null;
    _active = false;
    if (_timer != null) {
      _timer!.cancel();
      _timer = null;
      final remaining = _expiresAt?.difference(DateTime.now());
      _remainingWhileUnmounted = remaining == null || remaining.isNegative
          ? Duration.zero
          : remaining;
      _expiresAt = null;
    }
  }

  /// "Manter mensagem": cancela o prazo sem reexibir/reanunciar a
  /// mensagem, avisa que ela ficou e leva o foco ao botão de fechar
  /// (o botão Manter some da tela ao ser usado).
  static void keep() {
    if (!_active) return;
    _timer?.cancel();
    _timer = null;
    _kept = true;
    _expiresAt = null;
    _remainingWhileUnmounted = null;
    final context = _messenger?.context;
    if (context != null &&
        context.mounted &&
        MediaQuery.supportsAnnounceOf(context)) {
      SemanticsService.sendAnnouncement(
        View.of(context),
        'Mensagem mantida na tela. Use o botão Fechar mensagem '
        'para dispensar.',
        Directionality.of(context),
      );
    }
    if (closeFocusNode.context != null) closeFocusNode.requestFocus();
  }

  /// Fecha a mensagem (botão Fechar, Esc ou expiração do prazo). Se
  /// o foco de teclado estava nos botões dela, ele volta para onde a
  /// pessoa estava antes do Alt+M; sem Alt+M válido nesta tela
  /// (chegou por Tab, ou a mensagem atravessou uma navegação), volta
  /// para o conteúdo da tela atual — [fallbackFocus] dela, ou o
  /// registrado — nunca para o início da ordem de Tab nem para uma
  /// tela descartada. Se o foco estava em outro lugar (Esc no meio
  /// da navegação, toque do leitor), ele não é movido.
  static void dismiss({FocusNode? fallbackFocus}) {
    if (!_active) return;
    if (fallbackFocus != null) _fallbackFocus = fallbackFocus;
    _timer?.cancel();
    _timer = null;
    _active = false;
    _dismissedGeneration = _generation;
    _expiresAt = null;
    _remainingWhileUnmounted = null;
    final primary = FocusManager.instance.primaryFocus;
    final focusInMessage =
        primary == keepFocusNode || primary == closeFocusNode;
    final messenger = _messenger;
    if (messenger != null && messenger.mounted) {
      messenger.hideCurrentSnackBar();
    }
    if (focusInMessage) {
      if (_usableFocus(_returnFocus)) {
        _returnFocus!.requestFocus();
      } else if (_usableFocus(_fallbackFocus)) {
        _fallbackFocus!.requestFocus();
      } else if (_usableFocus(_currentPageFallback)) {
        _currentPageFallback!.requestFocus();
      }
    }
    _returnFocus = null;
  }

  /// Alt+M: foco direto no primeiro botão da mensagem (Manter, ou
  /// Fechar se ela já é persistente/mantida), guardando de onde o
  /// foco veio para devolvê-lo ao fechar. [fallbackFocus] atualiza o
  /// conteúdo de destino para a tela atual (a mensagem sobrevive à
  /// troca de tela). Falso se não há mensagem montada.
  static bool focusControls({FocusNode? fallbackFocus}) {
    if (!_active) return false;
    final target = _kept ? closeFocusNode : keepFocusNode;
    if (target.context == null) return false;
    if (fallbackFocus != null) _fallbackFocus = fallbackFocus;
    final primary = FocusManager.instance.primaryFocus;
    if (primary != keepFocusNode && primary != closeFocusNode) {
      _returnFocus = primary;
    }
    target.requestFocus();
    return true;
  }
}

/// Conteúdo da mensagem: texto em região viva (anúncio único), dica
/// visual de teclado e os botões Manter/Fechar com alvo de 48px e
/// foco visível sobre o fundo invertido do SnackBar.
///
/// Mensagem longa tem teto de altura (60% da tela): o texto rola
/// dentro do teto e os botões ficam fixos abaixo da área rolável,
/// sempre visíveis e alcançáveis — sem teto, a 320x640 com fonte a
/// 200% uma mensagem longa cobria a tela inteira e empurrava os
/// botões para fora. Mensagem curta continua curta (o teto é
/// máximo, não altura fixa).
class _MessageBarContent extends StatefulWidget {
  const _MessageBarContent({
    super.key,
    required this.message,
    required this.persistent,
    required this.shortcutsEnabled,
    required this.generation,
  });

  final String message;
  final bool persistent;
  final bool shortcutsEnabled;
  final int generation;

  @override
  State<_MessageBarContent> createState() => _MessageBarContentState();
}

class _MessageBarContentState extends State<_MessageBarContent> {
  bool _kept = false;
  final ScrollController _scrollController = ScrollController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Nascer (ou renascer em outro Scaffold após navegar) re-registra
    // a mensagem; "mantida" vem do estado compartilhado para o
    // botão Manter não reaparecer depois da navegação.
    final kept = _MessageBar._contentMounted(
      context,
      widget.generation,
      this,
      persistent: widget.persistent,
    );
    if (kept != _kept) _kept = kept;
  }

  @override
  void dispose() {
    _MessageBar._contentDisposed(widget.generation, this);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final buttonStyle = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll<Size>(Size(64, 48)),
      padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
        EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      ),
      foregroundColor: WidgetStatePropertyAll<Color>(scheme.inversePrimary),
      side: WidgetStateProperty.resolveWith<BorderSide?>((states) {
        if (states.contains(WidgetState.focused)) {
          return BorderSide(color: scheme.onInverseSurface, width: 3);
        }
        return null;
      }),
      overlayColor: WidgetStateProperty.resolveWith<Color?>((states) {
        if (states.contains(WidgetState.focused)) {
          return scheme.onInverseSurface.withValues(alpha: 0.22);
        }
        return null;
      }),
    );
    final hintText = widget.shortcutsEnabled
        ? 'Alt+M: botões da mensagem. Esc: fechar.'
        : 'Esc: fechar esta mensagem.';
    final hintStyle = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: scheme.onInverseSurface);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // Teto de 60% da tela, mas mensagem curta continua curta: o
        // viewport da rolagem estica até o teto se ele for só um
        // máximo, então a altura natural (texto + dica + botões,
        // medidos com a fonte/escala reais) limita o teto. Se a
        // medição errar por poucos pixels, quem absorve é a área
        // rolável do texto — os botões ficam fixos e visíveis.
        final cap = MediaQuery.sizeOf(context).height * 0.6;
        final natural = _naturalHeight(
          context,
          constraints.maxWidth,
          hintText: hintText,
          hintStyle: hintStyle,
        );
        final maxHeight = natural < cap ? natural : cap;
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              // Texto + dica rolam dentro do teto; os botões ficam fora
              // da rolagem, sempre visíveis.
              Flexible(
                fit: FlexFit.loose,
                child: Scrollbar(
                  controller: _scrollController,
                  child: SingleChildScrollView(
                    controller: _scrollController,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Semantics(
                          liveRegion: true,
                          child: Text(widget.message),
                        ),
                        const SizedBox(height: 4),
                        // Dica só visual: quem usa leitor de tela já recebe
                        // o anúncio e encontra os botões pela navegação;
                        // repetir a dica na semântica alongaria toda
                        // mensagem.
                        ExcludeSemantics(
                          child: Text(hintText, style: hintStyle),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Wrap, não Row: a 320px com fonte a 200% "Manter mensagem"
              // + "Fechar mensagem" não cabem lado a lado e a Row
              // transbordava (texto cortado/overflow). Empilhados, cada
              // botão quebra o próprio rótulo se ainda faltar largura.
              // Fora da área rolável: sempre visíveis, mesmo com o texto
              // longo rolado até o fim.
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 4,
                  children: <Widget>[
                    if (!_kept)
                      Semantics(
                        hint: 'Mantém esta mensagem na tela até você fechar',
                        child: TextButton(
                          focusNode: _MessageBar.keepFocusNode,
                          style: buttonStyle,
                          onPressed: () {
                            setState(() => _kept = true);
                            _MessageBar.keep();
                          },
                          child: const Text(
                            'Manter mensagem',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    TextButton(
                      focusNode: _MessageBar.closeFocusNode,
                      style: buttonStyle,
                      onPressed: () => _MessageBar.dismiss(),
                      child: const Text(
                        'Fechar mensagem',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Altura natural do conteúdo (mensagem + dica + botões) na
  /// largura disponível, com fonte e escala reais. Serve só para
  /// não esticar mensagem curta até o teto de 60% da tela.
  double _naturalHeight(
    BuildContext context,
    double width, {
    required String hintText,
    required TextStyle? hintStyle,
  }) {
    if (!width.isFinite || width <= 0) return double.infinity;
    final textScaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    Size measure(String text, TextStyle? style, double maxWidth) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: textScaler,
      )..layout(maxWidth: maxWidth);
      final size = painter.size;
      painter.dispose();
      return size;
    }

    final messageHeight = measure(
      widget.message,
      DefaultTextStyle.of(context).style,
      width,
    ).height;
    final hintHeight = measure(hintText, hintStyle, width).height;
    // Botões (Wrap com spacing 8 / runSpacing 4, padding 12, alvo
    // mínimo 64x48): simula as linhas como o Wrap as monta.
    final labelStyle = Theme.of(context).textTheme.labelLarge;
    final labels = <String>[if (!_kept) 'Manter mensagem', 'Fechar mensagem'];
    var buttonsHeight = 0.0;
    var rowWidth = 0.0;
    var rowHeight = 0.0;
    for (final label in labels) {
      final singleLine = measure(label, labelStyle, double.infinity);
      final buttonWidth = (singleLine.width + 24).clamp(64.0, width);
      final textHeight = singleLine.width + 24 <= width
          ? singleLine.height
          : measure(label, labelStyle, width - 24).height;
      final buttonHeight = textHeight + 24 < 48 ? 48.0 : textHeight + 24;
      if (rowWidth > 0 && rowWidth + 8 + buttonWidth > width) {
        buttonsHeight += rowHeight + 4;
        rowWidth = buttonWidth;
        rowHeight = buttonHeight;
      } else {
        rowWidth += (rowWidth > 0 ? 8 : 0) + buttonWidth;
        if (buttonHeight > rowHeight) rowHeight = buttonHeight;
      }
    }
    buttonsHeight += rowHeight;
    // +4 de respiro para arredondamento de linha.
    return messageHeight + 4 + hintHeight + buttonsHeight + 4;
  }
}
