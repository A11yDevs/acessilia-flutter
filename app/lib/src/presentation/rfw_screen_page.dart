import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rfw/formats.dart';
import 'package:rfw/rfw.dart';

import '../data/api_service.dart';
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

  @override
  State<RfwScreenPage> createState() => _RfwScreenPageState();
}

class _RfwScreenPageState extends State<RfwScreenPage> {
  static const LibraryName _coreWidgetsName =
      LibraryName(<String>['core', 'widgets']);
  static const LibraryName _materialWidgetsName =
      LibraryName(<String>['core', 'material']);
  static const LibraryName _accessibilityWidgetsName =
      LibraryName(<String>['acessilia', 'accessibility']);
  static const LibraryName _formWidgetsName =
      LibraryName(<String>['acessilia', 'forms']);
  static const LibraryName _mainName = LibraryName(<String>['main']);

  late final Runtime _runtime;
  DynamicContent _data = DynamicContent();
  final Map<String, Object> _formValues = <String, Object>{};
  ApiService? apiService;
  final AudioPlayer _audioPlayer = AudioPlayer();
  RfwFetchResult? _result;
  Object? _error;
  bool _isLoading = true;
  bool _isSubmitting = false;
  Uint8List? _lastAudioBytes;
  bool _isPlaying = false;
  final FocusNode _focusNode = FocusNode();
  final FocusNode _contentFocusNode = FocusNode(
    debugLabel: 'conteudo-principal',
  );
  final FocusNode _skipLinkFocusNode = FocusNode(debugLabel: 'skip-link');
  bool _skipLinkFocused = false;
  bool _contentFocused = false;

  /// Preferências correntes: começam das do app e acompanham cada mudança
  /// feita nesta tela (para compor a próxima mudança sem perder as outras).
  late AccessibilityPreferences _preferences;

  @override
  void initState() {
    super.initState();
    _preferences = widget.preferences;
    _runtime = Runtime()
      ..update(_coreWidgetsName, createCoreWidgets())
      ..update(_materialWidgetsName, createMaterialWidgets())
      ..update(_accessibilityWidgetsName, createAcessiliaAccessibilityWidgets())
      ..update(_formWidgetsName, createAcessiliaFormWidgets());
    _audioPlayer.playerStateStream.listen((state) {
      if (mounted) {
        setState(() => _isPlaying = state.playing);
      }
    });
    _loadScreen();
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
    _audioPlayer.dispose();
    _runtime.dispose();
    _focusNode.dispose();
    _contentFocusNode.dispose();
    _skipLinkFocusNode.dispose();
    super.dispose();
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final alt = HardwareKeyboard.instance.isAltPressed;
    if (event.logicalKey == LogicalKeyboardKey.f5) {
      _loadScreen();
      return KeyEventResult.handled;
    }
    // Alt+1: ir direto ao conteúdo principal (equivale ao skip link).
    if (alt && event.logicalKey == LogicalKeyboardKey.digit1) {
      _focusMainContent();
      return KeyEventResult.handled;
    }
    // Alt+H / F1: ajuda de atalhos de teclado.
    if ((alt && event.logicalKey == LogicalKeyboardKey.keyH) ||
        event.logicalKey == LogicalKeyboardKey.f1) {
      _showKeyboardHelp();
      return KeyEventResult.handled;
    }
    // Alt+Seta esquerda: voltar.
    if (alt && event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      if (Navigator.of(context).canPop()) Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _focusMainContent() {
    // Foca o contêiner do conteúdo principal (fora da ordem de Tab): o
    // próximo Tab vai para o primeiro elemento interativo da tela.
    _contentFocusNode.requestFocus();
  }

  void _showKeyboardHelp() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Atalhos de teclado'),
        content: const SingleChildScrollView(
          child: Text(
            'Tab e Shift+Tab: navegar entre elementos interativos.\n'
            'Enter ou Espaço: ativar botão ou item selecionado.\n'
            'Alt+1: ir direto ao conteúdo principal.\n'
            'Alt+Seta para a esquerda: voltar à tela anterior.\n'
            'F5: recarregar a tela.\n'
            'Alt+H ou F1: mostrar esta ajuda.\n'
            'Alt+R: mostrar ou esconder a régua de leitura (quando ativada '
            'nas preferências).\n'
            'Alt+Seta para cima/baixo: mover a régua de leitura '
            '(com Shift, passo maior).\n'
            'Alt+Home / Alt+End: régua para o topo ou fim da tela.',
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
  }

  Future<void> _loadScreen() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final result = await widget.repository.fetchScreen(
        widget.screenId,
        queryParams: widget.queryParams,
      );
      if (!mounted) return;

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
      _data = DynamicContent(result.screen.initialData);

      setState(() {
        _result = result;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _isLoading = false;
      });
    }
  }

  /// Mostra uma mensagem anunciada por leitores de tela (região viva).
  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Semantics(liveRegion: true, child: Text(message)),
        duration: const Duration(seconds: 6),
      ),
    );
  }

  /// Traduz erros técnicos para uma frase compreensível. Nunca exibir
  /// `'$error'`, códigos internos ou stack traces para o usuário.
  String _friendlyError(Object error, String action) {
    // Mensagem do servidor já escrita para o usuário é aproveitada.
    if (error is ApiException &&
        error.message.trim().isNotEmpty &&
        !error.message.contains(RegExp(r'\d{3}'))) {
      return error.message;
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
    if (text.contains('401') || text.contains('403') ||
        text.contains('unauthorized') || text.contains('forbidden')) {
      return 'Você não tem permissão para $action. '
          'Entre novamente e tente outra vez.';
    }
    if (text.contains('404')) {
      return 'Não encontramos o que você procura ao $action.';
    }
    if (text.contains('500') || text.contains('502') ||
        text.contains('503')) {
      return 'O servidor teve um problema ao $action. '
          'Tente novamente em alguns minutos.';
    }
    return 'Não foi possível $action. Tente novamente.';
  }

  Future<void> _handleEvent(String name, DynamicMap arguments) async {
    switch (name) {
      case 'navigate':
        final targetScreenId = arguments['screenId'] as String?;
        if (targetScreenId == null || targetScreenId.isEmpty) return;

        final query = <String, String>{};
        for (final entry in arguments.entries) {
          if (entry.key != 'screenId' &&
              entry.key != 'endpoint' &&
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
      case 'back':
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      case 'refresh':
        await _loadScreen();
      case 'fieldChanged':
        final key = arguments['key'] as String?;
        final value = arguments['value'];
        if (key != null && value != null) {
          _formValues[key] = value;
          _data.update('form', Map<String, Object>.from(_formValues));
          _applyPreferenceField(key, value);
        }
      case 'submit':
        final endpoint =
            arguments['endpoint'] as String? ?? '/api/v1/actions/submit';
        await _submitForm(endpoint, arguments);
      case 'tts':
        await _handleTtsEvent(arguments);
      case 'playAudio':
        await _handlePlayAudioEvent(arguments);
    }
  }

  /// Preferências mudam na hora (sem esperar o botão Salvar): contraste,
  /// fonte para dislexia, tamanho da fonte e régua de leitura.
  void _applyPreferenceField(String key, Object value) {
    switch (key) {
      case 'highContrast':
        if (value is bool) {
          _applyPreferences(_preferences.copyWith(
            highContrast: value,
            contrastMode: value ? 'high' : 'normal',
          ));
        }
      case 'contrastMode':
        // A tela pode enviar bool (interruptor) ou 'high'/'normal'.
        final high = value == true || value == 'high';
        _applyPreferences(_preferences.copyWith(
          highContrast: high,
          contrastMode: high ? 'high' : 'normal',
        ));
      case 'dyslexiaFont':
        if (value is bool) {
          _applyPreferences(_preferences.copyWith(dyslexiaFont: value));
        }
      case 'fontSize':
        if (value is num) {
          _applyPreferences(
            _preferences.copyWith(fontSize: value.toDouble()),
          );
        }
      case 'readingRuler':
        if (value is bool) {
          _applyPreferences(_preferences.copyWith(readingRuler: value));
        }
      case 'preferredDownloadFormat':
        if (value is String) {
          _applyPreferences(
            _preferences.copyWith(preferredDownloadFormat: value),
          );
        }
    }
  }

  Future<void> _handleTtsEvent(DynamicMap arguments) async {
    final api = widget.apiService;
    if (api == null) return;
    final text = arguments['text'] as String?;
    if (text == null || text.isEmpty) return;
    final voice = arguments['voice'] as String? ?? 'pt_BR-cadu-medium';
    final rate =
        (arguments['rate'] as num?)?.toDouble() ?? 1.0;
    try {
      final result = await api.synthesizeTts(
        text: text,
        voice: voice,
        rate: rate,
      );
      if (mounted) {
        setState(() => _lastAudioBytes = result.audioBytes);
      }
    } catch (error) {
      _showMessage(_friendlyError(error, 'gerar o áudio do texto'));
    }
  }

  Future<void> _handlePlayAudioEvent(DynamicMap arguments) async {
    final url = arguments['url'] as String?;
    if (url == null || url.isEmpty) return;
    try {
      final bytes = await widget.repository.downloadAudio(url);
      if (bytes != null && mounted) {
        setState(() => _lastAudioBytes = bytes);
      }
    } catch (error) {
      _showMessage(_friendlyError(error, 'baixar o áudio'));
    }
  }

  Future<void> _submitForm(String endpoint, [DynamicMap? arguments]) async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);

    final api = widget.apiService;

    // Rotas com resposta tipada são tratadas pelo ApiService.
    if (api != null) {
      switch (endpoint) {
        case '/api/v1/usuarios/preferencias':
          await _submitPreferences(api);
          setState(() => _isSubmitting = false);
          return;
        case '/api/v1/accessibility-requests':
          await _submitAccessibilityRequest(api, arguments);
          setState(() => _isSubmitting = false);
          return;
        case '/api/v1/admin/backups':
          await _submitBackup(api, arguments);
          setState(() => _isSubmitting = false);
          return;
        case '/api/v1/admin/system-config':
          await _submitSystemConfig(api, arguments);
          setState(() => _isSubmitting = false);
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
        _showMessage('Informe seu e-mail e sua senha para entrar.');
        setState(() => _isSubmitting = false);
        return;
      }
      if (!_looksLikeEmail(email)) {
        _showMessage(
          'Informe um e-mail válido, por exemplo nome@instituicao.br.',
        );
        setState(() => _isSubmitting = false);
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
            );
          }
        }
        setState(() => _isSubmitting = false);
        return;
      } catch (error) {
        if (mounted) {
          _showMessage(_friendlyError(error, 'entrar na sua conta'));
        }
        setState(() => _isSubmitting = false);
        return;
      }
    }

    try {
      final message = await widget.repository.submitForm(endpoint, _formValues);
      if (mounted) {
        _showMessage(message);
      }
    } catch (error) {
      if (mounted) {
        final message = error is RfwSubmitException
            ? error.message
            : error is ArgumentError
                ? 'Este envio não é permitido pelo aplicativo.'
                : _friendlyError(error, 'enviar os dados');
        _showMessage(message);
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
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
    final fontSize = (_formValues['fontSize'] as num?)?.toInt() ??
        _preferences.fontSize.toInt();
    final format = (_formValues['preferredDownloadFormat'] as String?) ??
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Preferências salvas com sucesso.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_friendlyError(error, 'salvar as preferências'))),
        );
      }
    }
  }

  Future<void> _submitAccessibilityRequest(
    ApiService api,
    DynamicMap? arguments,
  ) async {
    final materialId = (arguments?['materialId'] as String?) ??
        (_formValues['materialId'] as String?) ??
        '';
    final requestType = (arguments?['requestType'] as String?) ??
        (_formValues['type'] as String?) ??
        '';
    final description = (arguments?['description'] as String?) ??
        (_formValues['description'] as String?) ??
        '';
    if (materialId.isEmpty || requestType.isEmpty || description.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Preencha todos os campos da solicitação.'),
          ),
        );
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.success
                  ? 'Solicitação de acessibilidade submetida.'
                  : result.message,
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_friendlyError(error, 'enviar a solicitação'))),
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.success
                  ? 'Backup criado com sucesso.'
                  : result.message,
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_friendlyError(error, 'criar o backup'))),
        );
      }
    }
  }

  Future<void> _submitSystemConfig(ApiService api, DynamicMap? arguments) async {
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.success
                  ? 'Configuração atualizada com sucesso.'
                  : 'Falha ao atualizar configuração.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_friendlyError(error, 'atualizar a configuração'))),
        );
      }
    }
  }

  Future<void> _navigateToDashboard({required String userName, required String role}) async {
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => RfwScreenPage(
          screenId: 'dashboard',
          queryParams: <String, String>{
            'userName': userName,
            'role': role,
          },
          repository: widget.repository,
          apiService: widget.apiService,
          preferences: _preferences,
          onPreferencesChanged: _applyPreferences,
        ),
      ),
    );
  }

  /// Aplica uma mudança de preferência em tempo real e repassa ao app.
  void _applyPreferences(AccessibilityPreferences next) {
    if (next == _preferences) return;
    setState(() => _preferences = next);
    widget.onPreferencesChanged?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final screen = _result?.screen;

    // Focus apenas escuta atalhos (canRequestFocus: false): não é parada de
    // Tab e não compete por autofocus (nenhum autofocus na página: o foco
    // inicial não é roubado do leitor de tela). O primeiro Tab cai no link
    // "Ir para o conteúdo principal", que aparece ao ser focado.
    return Focus(
      focusNode: _focusNode,
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        appBar: AppBar(
          title: Semantics(
            header: true,
            headingLevel: 1,
            child: Text(screen?.title ?? 'Carregando…'),
          ),
          actions: <Widget>[
            IconButton(
              tooltip: 'Atalhos de teclado (Alt+H)',
              icon: const Icon(Icons.keyboard_outlined),
              onPressed: _showKeyboardHelp,
            ),
            IconButton(
              tooltip: 'Recarregar tela (F5)',
              icon: const Icon(Icons.refresh),
              onPressed: _loadScreen,
            ),
          ],
        ),
        body: Column(
          children: <Widget>[
            _buildSkipLink(),
            Expanded(child: _buildBody(screen)),
          ],
        ),
      ),
    );
  }

  /// Skip link: primeiro elemento focável da tela. Fica oculto visualmente
  /// até receber foco de teclado; então aparece com contorno forte.
  Widget _buildSkipLink() {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: Semantics(
        button: true,
        label: 'Ir para o conteúdo principal',
        onTap: _focusMainContent,
        child: Focus(
          focusNode: _skipLinkFocusNode,
          onFocusChange: (focused) =>
              setState(() => _skipLinkFocused = focused),
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent &&
                (event.logicalKey == LogicalKeyboardKey.enter ||
                    event.logicalKey == LogicalKeyboardKey.space)) {
              _focusMainContent();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: GestureDetector(
            onTap: _focusMainContent,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              height: _skipLinkFocused ? 48 : 1,
              margin: _skipLinkFocused
                  ? const EdgeInsets.fromLTRB(16, 8, 16, 0)
                  : EdgeInsets.zero,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: scheme.primary,
                borderRadius: BorderRadius.circular(8),
                border: _skipLinkFocused
                    ? Border.all(color: scheme.onPrimary, width: 3)
                    : null,
              ),
              alignment: Alignment.centerLeft,
              child: _skipLinkFocused
                  ? Text(
                      'Ir para o conteúdo principal',
                      style: TextStyle(
                        color: scheme.onPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(RfwScreenData? screen) {
    if (_isLoading) {
      // Anunciado uma vez só (como AccessibleLoading): o rótulo vive
      // no indicador e o texto visível sai da árvore de semântica,
      // senão o leitor de tela ouve "Carregando a tela" duas vezes.
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            CircularProgressIndicator(semanticsLabel: 'Carregando a tela'),
            SizedBox(height: 16),
            ExcludeSemantics(child: Text('Carregando a tela…')),
          ],
        ),
      );
    }

    if (_error != null || screen == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const ExcludeSemantics(child: Icon(Icons.cloud_off, size: 48)),
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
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
                onPressed: _loadScreen,
                icon: const ExcludeSemantics(child: Icon(Icons.refresh)),
                label: const Text('Tentar Novamente'),
              ),
            ],
          ),
        ),
      );
    }

    final showBanner =
        (_result?.isFromCache ?? false) || (_result?.isOfflineFallback ?? false);

    return Column(
      children: <Widget>[
        if (showBanner)
          MaterialBanner(
            content: Text(
              _result!.isFromCache
                  ? 'Exibindo versão em cache (sem conexão com o servidor).'
                  : 'Servidor indisponível — exibindo fallback offline.',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: _loadScreen,
                child: const Text('Reconectar'),
              ),
            ],
          ),
        if (_isSubmitting)
          const LinearProgressIndicator(semanticsLabel: 'Enviando dados'),
        if (_lastAudioBytes != null) _buildAudioPlayer(),
        Expanded(
          child: Focus(
            focusNode: _contentFocusNode,
            // Fora da ordem de Tab: só recebe foco pelo skip link/Alt+1.
            skipTraversal: true,
            onFocusChange: (focused) =>
                setState(() => _contentFocused = focused),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: _contentFocused
                    ? Border.all(
                        color: Theme.of(context).colorScheme.primary,
                        width: 3,
                      )
                    : null,
              ),
              child: RemoteWidget(
                runtime: _runtime,
                data: _data,
                widget: const FullyQualifiedWidgetName(_mainName, 'root'),
                onEvent: _handleEvent,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAudioPlayer() {
    final actionLabel = _isPlaying ? 'Pausar áudio' : 'Ouvir áudio';
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Card(
        child: ListTile(
          leading: const ExcludeSemantics(child: Icon(Icons.audiotrack)),
          title: const Text('Áudio do texto disponível'),
          subtitle: Text(
            _isPlaying
                ? 'Reproduzindo agora. Use o botão ao lado para pausar.'
                : 'Use o botão ao lado para ouvir a leitura do texto.',
          ),
          trailing: IconButton(
            tooltip: actionLabel,
            icon: ExcludeSemantics(
              child: Icon(
                _isPlaying ? Icons.pause_circle : Icons.play_circle,
              ),
            ),
            iconSize: 32,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: _togglePlayback,
          ),
        ),
      ),
    );
  }

  Future<void> _togglePlayback() async {
    if (_lastAudioBytes == null) return;
    if (_audioPlayer.playing) {
      await _audioPlayer.pause();
      if (mounted) setState(() => _isPlaying = false);
      return;
    }
    try {
      final uri = Uri.dataFromBytes(_lastAudioBytes!, mimeType: 'audio/wav');
      final source = AudioSource.uri(uri);
      await _audioPlayer.setAudioSource(source);
      await _audioPlayer.play();
      if (mounted) setState(() => _isPlaying = true);
    } catch (error) {
      _showMessage(_friendlyError(error, 'reproduzir o áudio'));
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
