import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'src/data/api_service.dart';
import 'src/data/notification_stream.dart';
import 'src/data/rfw_repository.dart';
import 'src/presentation/accessibility_preferences.dart';
import 'src/presentation/high_contrast_theme.dart';
import 'src/presentation/rfw_screen_page.dart';

// Build version: 2026-12-13-windows-build
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Backend de audio Linux/Windows (media_kit/libmpv) para o
  // just_audio; nas demais plataformas nao registra nada.
  try {
    JustAudioMediaKit.ensureInitialized();
  } catch (_) {
    // Sem libmpv utilizável: o app abre e só o TTS fica sem
    // reprodução (erro tratado na tela), nunca o app inteiro.
  }
  // Sessão salva abre direto no painel: abrir sempre na home de
  // boas-vindas anônima fazia quem já tinha entrado parecer
  // deslogado (texto de boas-vindas + "Entrar na sua conta").
  String? token;
  try {
    final prefs = await SharedPreferences.getInstance();
    token = prefs.getString(ApiService.tokenPrefsKey);
  } catch (_) {
    // Sem acesso às preferências: abre na home pública.
  }
  runApp(AcessiliaApp(initialScreenId: initialScreenIdForToken(token)));
}

/// Tela inicial conforme a sessão salva neste aparelho.
String initialScreenIdForToken(String? token) =>
    token != null && token.isNotEmpty ? 'dashboard' : 'home';

class AcessiliaApp extends StatefulWidget {
  AcessiliaApp({
    super.key,
    RfwRepository? repository,
    this.initialScreenId = 'home',
  })  : repository = repository ?? RfwRepository(),
        apiService = ApiService();

  final RfwRepository repository;
  final ApiService apiService;

  /// 'dashboard' quando há sessão salva; 'home' (boas-vindas
  /// pública) caso contrário. Ver [initialScreenIdForToken].
  final String initialScreenId;

  @override
  State<AcessiliaApp> createState() => _AcessiliaAppState();
}

class _AcessiliaAppState extends State<AcessiliaApp> {
  AccessibilityPreferences _preferences = const AccessibilityPreferences();
  String? _userId;

  /// Uma conexão SSE por app (não uma por tela da pilha): anuncia
  /// notificação nova ao leitor de tela sem roubar foco e republica
  /// o evento para a tela de notificações aberta se atualizar.
  late final NotificationStreamClient _notificationStream;
  final GlobalKey<NavigatorState> _navigatorKey =
      GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    _notificationStream = NotificationStreamClient(
      baseUrl: widget.repository.baseUrl,
    );
    _notificationStream.start(_onNotificationEvent);
    _loadAccessibilityPreferences();
  }

  void _onNotificationEvent(NotificationEvent event) {
    widget.repository.publishNotificationEvent(event);
    final announcement = event.announcement;
    if (announcement == null) return;
    final context = _navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    if (!MediaQuery.supportsAnnounceOf(context)) return;
    SemanticsService.sendAnnouncement(
      View.of(context),
      announcement,
      Directionality.of(context),
    );
  }

  @override
  void dispose() {
    _notificationStream.stop();
    widget.repository.dispose();
    widget.apiService.dispose();
    super.dispose();
  }

  Future<void> _loadAccessibilityPreferences() async {
    // First load from local cache (SharedPreferences) for instant UI
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _preferences = AccessibilityPreferences(
        highContrast: prefs.getBool('highContrast') ?? false,
        fontSize: (prefs.getDouble('fontSize') ?? 16.0).clamp(12.0, 28.0),
        dyslexiaFont: prefs.getBool('dyslexiaFont') ?? false,
        readingRuler: prefs.getBool('readingRuler') ?? false,
        rulerFollowsMouse: prefs.getBool('rulerFollowsMouse') ?? true,
        contrastMode: prefs.getString('contrastMode') ?? 'normal',
        preferredDownloadFormat:
            prefs.getString('preferredDownloadFormat') ?? 'HTML',
        keyboardShortcutsEnabled:
            prefs.getBool('keyboardShortcutsEnabled') ?? true,
      );
      _userId = prefs.getString('acessilia_user_id');
    });

    // Then try to load from server if user is logged in
    if (_userId != null && _userId!.isNotEmpty) {
      try {
        final serverPrefs = await widget.apiService.getPreferences(_userId!);
        if (mounted) {
          setState(() {
            _preferences = _preferences.copyWith(
              highContrast: serverPrefs.contrastMode == 'high',
              fontSize: serverPrefs.fontSize.toDouble(),
              dyslexiaFont: serverPrefs.dyslexiaFont,
              readingRuler: serverPrefs.readingRuler,
              preferredDownloadFormat: serverPrefs.preferredDownloadFormat,
              contrastMode: serverPrefs.contrastMode,
            );
          });
          await _cachePreferencesLocally();
        }
      } catch (_) {
        // Silent fail - keep local preferences
      }
    }
  }

  Future<void> _cachePreferencesLocally() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('highContrast', _preferences.highContrast);
    await prefs.setDouble('fontSize', _preferences.fontSize);
    await prefs.setBool('dyslexiaFont', _preferences.dyslexiaFont);
    await prefs.setBool('readingRuler', _preferences.readingRuler);
    await prefs.setBool('rulerFollowsMouse', _preferences.rulerFollowsMouse);
    await prefs.setString('contrastMode', _preferences.contrastMode);
    await prefs.setString(
      'preferredDownloadFormat',
      _preferences.preferredDownloadFormat,
    );
    await prefs.setBool(
      'keyboardShortcutsEnabled',
      _preferences.keyboardShortcutsEnabled,
    );
  }

  /// Aplica QUALQUER preferência (contraste, fonte, tamanho, régua) em tempo
  /// real: reconstrói tema/fonte/régua na hora e persiste localmente. Não
  /// depende de salvar no servidor.
  void _onPreferencesChanged(AccessibilityPreferences next) {
    if (next == _preferences) return;
    setState(() => _preferences = next);
    _cachePreferencesLocally();
  }

  @override
  Widget build(BuildContext context) {
    final prefs = _preferences;
    // Recursos de acessibilidade do sistema operacional também contam:
    // alto contraste e texto em negrito do SO não são ignorados.
    final osFeatures =
        View.of(context).platformDispatcher.accessibilityFeatures;
    final highContrast = prefs.highContrast || osFeatures.highContrast;

    return MaterialApp(
      navigatorKey: _navigatorKey,
      onGenerateTitle: (context) => 'Acessília',
      debugShowCheckedModeBanner: false,
      // Português brasileiro de verdade: textos internos do Flutter
      // (botões de diálogo, fechar, etc.) e direção de leitura em pt-BR.
      locale: const Locale('pt', 'BR'),
      supportedLocales: const <Locale>[
        Locale('pt', 'BR'),
        Locale('pt'),
      ],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: _buildTheme(
        brightness: Brightness.light,
        prefs: prefs,
        highContrast: highContrast,
        boldText: osFeatures.boldText,
      ),
      darkTheme: _buildTheme(
        brightness: Brightness.dark,
        prefs: prefs,
        highContrast: highContrast,
        boldText: osFeatures.boldText,
      ),
      themeMode: ThemeMode.system,
      // A régua envolve o Navigator inteiro (builder), não só a home:
      // continua valendo nas telas navegadas e em diálogos.
      builder: (context, child) {
        // Tamanho da fonte como textScaler, não como fator do tema:
        // assim TODO texto escala com a preferência, inclusive o que a
        // tela remota manda com fontSize explícito (metadado de 12px
        // nas notificações/avaliações ignorava a preferência quando a
        // escala vivia só no TextTheme). O scaler do sistema continua
        // valendo por cima (composto, não substituído).
        final mediaQuery = MediaQuery.of(context);
        return MediaQuery(
          data: mediaQuery.copyWith(
            textScaler: _PreferenceTextScaler(
              system: mediaQuery.textScaler,
              factor: prefs.fontSize / 16.0,
            ),
          ),
          child: ReadingRulerOverlay(
            enabled: prefs.readingRuler,
            followMouse: prefs.rulerFollowsMouse,
            shortcutsEnabled: prefs.keyboardShortcutsEnabled,
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
      home: RfwScreenPage(
        screenId: widget.initialScreenId,
        // Na home pública o primeiro Tab é o skip link (sem foco
        // roubado); no painel de quem já entrou, o foco vai ao
        // conteúdo e o título é anunciado, como em qualquer troca
        // de tela autenticada.
        focusContentOnLoad: widget.initialScreenId != 'home',
        repository: widget.repository,
        apiService: widget.apiService,
        preferences: prefs,
        onPreferencesChanged: _onPreferencesChanged,
      ),
    );
  }

  ThemeData _buildTheme({
    required Brightness brightness,
    required AccessibilityPreferences prefs,
    required bool highContrast,
    required bool boldText,
  }) {
    final isDark = brightness == Brightness.dark;
    // OpenDyslexic empacotada em assets/fonts/ e declarada no pubspec.yaml.
    final baseTextTheme =
        isDark ? ThemeData.dark().textTheme : ThemeData.light().textTheme;
    // Sem fontSizeFactor aqui: o tamanho vem do textScaler no builder
    // (ver acima), para alcançar também fontSize explícito da tela.
    final scaledTextTheme = baseTextTheme.apply(
      fontFamily: prefs.dyslexiaFont ? 'OpenDyslexic' : null,
    );
    // TextTheme.apply não tem fontWeightDelta (só TextStyle.apply tem):
    // o negrito do sistema operacional é aplicado estilo a estilo.
    final textTheme =
        boldText ? _boldenTextTheme(scaledTextTheme) : scaledTextTheme;
    final colorScheme = acessiliaColorScheme(
      brightness: brightness,
      highContrast: highContrast,
    );

    final theme = ThemeData(
      colorScheme: colorScheme,
      // Material 3 já é o padrão; useMaterial3 é desnecessário.
      textTheme: textTheme,
      visualDensity: VisualDensity.adaptivePlatformDensity,
      // Transições respeitam "reduzir movimento" do sistema.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: _ReducedMotionPageTransitionsBuilder(),
          TargetPlatform.iOS: _ReducedMotionPageTransitionsBuilder(),
          TargetPlatform.linux: _ReducedMotionPageTransitionsBuilder(),
          TargetPlatform.macOS: _ReducedMotionPageTransitionsBuilder(),
          TargetPlatform.windows: _ReducedMotionPageTransitionsBuilder(),
          TargetPlatform.fuchsia: _ReducedMotionPageTransitionsBuilder(),
        },
      ),
      // Foco de teclado sempre visível e forte em todo o app.
      focusColor: colorScheme.primary.withValues(alpha: 0.22),
      hoverColor: colorScheme.primary.withValues(alpha: 0.10),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: accessibleButtonStyleForScheme(colorScheme),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: accessibleButtonStyleForScheme(colorScheme),
      ),
      textButtonTheme: TextButtonThemeData(
        style: accessibleButtonStyleForScheme(
          colorScheme,
          minimumSize: const Size(64, 48),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll<Size>(Size(48, 48)),
          side: WidgetStateProperty.resolveWith<BorderSide?>((states) {
            if (states.contains(WidgetState.focused)) {
              return BorderSide(color: colorScheme.primary, width: 3);
            }
            return null;
          }),
          overlayColor: WidgetStateProperty.resolveWith<Color?>((states) {
            if (states.contains(WidgetState.focused)) {
              return colorScheme.primary.withValues(alpha: 0.22);
            }
            return null;
          }),
        ),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        border: const OutlineInputBorder(),
        focusedBorder: OutlineInputBorder(
          borderSide: BorderSide(color: colorScheme.primary, width: 3),
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: colorScheme.primary,
        thumbColor: colorScheme.primary,
        overlayColor: colorScheme.primary.withValues(alpha: 0.22),
        valueIndicatorColor: colorScheme.primary,
        valueIndicatorTextStyle: TextStyle(color: colorScheme.onPrimary),
      ),
      switchTheme: SwitchThemeData(
        overlayColor: WidgetStateProperty.resolveWith<Color?>((states) {
          if (states.contains(WidgetState.focused)) {
            return colorScheme.primary.withValues(alpha: 0.22);
          }
          return null;
        }),
      ),
      snackBarTheme: SnackBarThemeData(
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: colorScheme.onInverseSurface,
        ),
        actionTextColor: colorScheme.inversePrimary,
        closeIconColor: colorScheme.onInverseSurface,
      ),
    );
    return highContrast ? applyHighContrast(theme) : theme;
  }
}

/// Um degrau a mais de negrito em todos os estilos do tema (texto em
/// negrito do sistema operacional). Estilo sem peso definido ganha
/// semibold, em vez de disparar a asserção de `TextStyle.apply`.
TextTheme _boldenTextTheme(TextTheme theme) {
  TextStyle? bolder(TextStyle? style) {
    if (style == null) return null;
    if (style.fontWeight == null) {
      return style.copyWith(fontWeight: FontWeight.w600);
    }
    return style.apply(fontWeightDelta: 1);
  }

  return theme.copyWith(
    displayLarge: bolder(theme.displayLarge),
    displayMedium: bolder(theme.displayMedium),
    displaySmall: bolder(theme.displaySmall),
    headlineLarge: bolder(theme.headlineLarge),
    headlineMedium: bolder(theme.headlineMedium),
    headlineSmall: bolder(theme.headlineSmall),
    titleLarge: bolder(theme.titleLarge),
    titleMedium: bolder(theme.titleMedium),
    titleSmall: bolder(theme.titleSmall),
    bodyLarge: bolder(theme.bodyLarge),
    bodyMedium: bolder(theme.bodyMedium),
    bodySmall: bolder(theme.bodySmall),
    labelLarge: bolder(theme.labelLarge),
    labelMedium: bolder(theme.labelMedium),
    labelSmall: bolder(theme.labelSmall),
  );
}

/// Transição de página que some quando o sistema pede menos movimento
/// (MediaQuery.disableAnimations): troca de tela instantânea, sem deslize.
class _ReducedMotionPageTransitionsBuilder extends PageTransitionsBuilder {
  const _ReducedMotionPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return const FadeUpwardsPageTransitionsBuilder().buildTransitions(
      route,
      context,
      animation,
      secondaryAnimation,
      child,
    );
  }
}

/// Mesmo estilo de foco dos widgets locais, a partir do [ColorScheme] (o tema
/// é montado antes de existir um [BuildContext] do app).
ButtonStyle accessibleButtonStyleForScheme(
  ColorScheme scheme, {
  Size minimumSize = const Size(88, 48),
}) {
  return ButtonStyle(
    minimumSize: WidgetStatePropertyAll<Size>(minimumSize),
    padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
      EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    ),
    side: WidgetStateProperty.resolveWith<BorderSide?>((states) {
      if (states.contains(WidgetState.focused)) {
        return BorderSide(color: scheme.primary, width: 3);
      }
      return null;
    }),
    overlayColor: WidgetStateProperty.resolveWith<Color?>((states) {
      if (states.contains(WidgetState.focused)) {
        return scheme.primary.withValues(alpha: 0.22);
      }
      return null;
    }),
  );
}

/// textScaler que compõe a preferência de tamanho da fonte do app
/// com o scaler do sistema operacional: primeiro o tamanho nominal é
/// multiplicado pelo fator da preferência (fontSize/16) e depois o
/// sistema aplica a própria escala (que pode ser não linear).
/// É isso que faz texto com fontSize explícito da tela remota
/// (metadado de 12px) respeitar a preferência, não só o tema.
class _PreferenceTextScaler extends TextScaler {
  const _PreferenceTextScaler({required this.system, required this.factor});

  final TextScaler system;
  final double factor;

  @override
  double scale(double fontSize) => system.scale(fontSize * factor);

  @override
  double get textScaleFactor => system.textScaleFactor * factor;

  @override
  bool operator ==(Object other) =>
      other is _PreferenceTextScaler &&
      other.system == system &&
      other.factor == factor;

  @override
  int get hashCode => Object.hash(system, factor);
}

/// Régua de leitura: faixa horizontal apenas visual que acompanha o mouse
/// e o foco do teclado, sem roubar foco nem criar parada de Tab.
///
/// O overlay é [IgnorePointer]: nunca intercepta clique, toque, hover,
/// roda do mouse nem rolagem — tudo atravessa para o conteúdo embaixo,
/// inclusive botões de diálogo (a régua envolve o Navigator inteiro).
/// Quem move a régua é o mouse (só de passar, sem arrastar; desligável
/// em [followMouse]), o acompanhamento do foco e os atalhos abaixo.
/// Vale o último usado, com duas regras para a faixa não saltar:
/// - foco mudado por clique não a leva ao centro do elemento clicado;
/// - depois do teclado, o mouse só a retoma com um movimento de verdade
///   ([_mouseTakeoverDistance]), não com um tremor nem com o evento que
///   o navegador manda quando a tela rola sob o ponteiro parado.
///
/// Atalhos (funcionam com o foco em qualquer elemento da tela, via
/// [Shortcuts]/[Actions] no topo da árvore — sem autofocus competindo):
/// - Alt+R: mostra/esconde a régua;
/// - Alt+Seta para cima/baixo: move a régua (Shift = passo maior);
/// - Alt+Home / Alt+End: régua para o topo/fim da tela.
class ReadingRulerOverlay extends StatefulWidget {
  const ReadingRulerOverlay({
    super.key,
    required this.enabled,
    required this.child,
    this.shortcutsEnabled = true,
    this.followMouse = true,
  });

  final bool enabled;
  final Widget child;

  /// Desligado, o mouse não interfere em nada: a régua só segue o foco e
  /// os atalhos.
  final bool followMouse;

  /// Atalhos Alt+R/setas/Home/End desligáveis nas preferências
  /// (WCAG 2.1.4). Desligados, a régua continua seguindo o foco de
  /// teclado (o overlay segue [IgnorePointer], sem bloquear cliques).
  final bool shortcutsEnabled;

  @override
  State<ReadingRulerOverlay> createState() => _ReadingRulerOverlayState();
}

class _ReadingRulerOverlayState extends State<ReadingRulerOverlay> {
  late bool _showRuler = widget.enabled;

  /// Quanto o ponteiro precisa andar, em pixels lógicos, para tirar a
  /// régua do teclado.
  static const double _mouseTakeoverDistance = 12;

  /// A última ação foi do mouse (clique ou movimento)? Então a mudança de
  /// foco que vier é consequência dela, e não move a régua.
  bool _lastInputWasMouse = false;

  /// A régua está onde o teclado ou o foco a deixou.
  bool _keyboardLeads = false;

  Offset? _lastMousePosition;

  /// Onde o ponteiro estava quando o teclado assumiu a régua.
  Offset? _mouseAnchor;

  @override
  void initState() {
    super.initState();
    // Rota global: ouve o mouse sem entrar no hit test, então o
    // conteúdo continua recebendo tudo.
    GestureBinding.instance.pointerRouter.addGlobalRoute(_followMouse);
    HardwareKeyboard.instance.addHandler(_onKey);
    // A régua acompanha o foco de teclado: a faixa de leitura vai para o
    // elemento focado, em vez de cobrir/escurecer onde o foco está.
    FocusManager.instance.addListener(_followFocus);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_followFocus);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_followMouse);
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  static final Set<LogicalKeyboardKey> _modifierKeys = <LogicalKeyboardKey>{
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.altGraph,
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
  };

  /// A tecla sozinha não move nada: só diz que o próximo foco é dela.
  /// Modificador não conta: Alt+Tab, por exemplo, devolve o foco à janela
  /// sem a pessoa ter navegado no app.
  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent && !_modifierKeys.contains(event.logicalKey)) {
      _lastInputWasMouse = false;
    }
    return false;
  }

  void _giveLeadToKeyboard() {
    _keyboardLeads = true;
    _mouseAnchor = _lastMousePosition;
  }

  void _followMouse(PointerEvent event) {
    if (!widget.followMouse || event.kind != PointerDeviceKind.mouse) return;
    if (event is PointerDownEvent) {
      _lastInputWasMouse = true;
      return;
    }
    if (event is! PointerHoverEvent && event is! PointerMoveEvent) return;
    _lastMousePosition = event.position;
    if (!mounted || !_showRuler) return;
    if (_keyboardLeads) {
      final anchor = _mouseAnchor ??= event.position;
      if ((event.position - anchor).distance < _mouseTakeoverDistance) return;
      _keyboardLeads = false;
    }
    _lastInputWasMouse = true;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || box.size.height <= 0) return;
    final fraction = (box.globalToLocal(event.position).dy / box.size.height)
        .clamp(0.0, 1.0);
    if (fraction != _rulerFraction) {
      setState(() => _rulerFraction = fraction);
    }
  }

  void _followFocus() {
    if (!_showRuler || !mounted || _lastInputWasMouse) return;
    // Escopo não é elemento: é o que sobra quando nada está focado, e
    // segui-lo jogaria a régua para o meio da tela.
    if (FocusManager.instance.primaryFocus is FocusScopeNode) return;
    // Já, e não no próximo quadro: um tremor do mouse nesse intervalo
    // tomaria a régua de volta.
    _giveLeadToKeyboard();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_showRuler || _lastInputWasMouse) return;
      final node = FocusManager.instance.primaryFocus;
      if (node is FocusScopeNode) return;
      final renderObject = node?.context?.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.hasSize) return;
      final view = View.of(context);
      final screenHeight =
          view.physicalSize.height / view.devicePixelRatio;
      if (screenHeight <= 0) return;
      final center = renderObject.localToGlobal(
        Offset(renderObject.size.width / 2, renderObject.size.height / 2),
      );
      final fraction = (center.dy / screenHeight).clamp(0.0, 1.0);
      if ((fraction - _rulerFraction).abs() > 0.01) {
        setState(() => _rulerFraction = fraction);
      }
    });
  }

  /// Posição vertical da régua como fração da altura da tela (0–1), para
  /// sobreviver a redimensionamentos.
  double _rulerFraction = 0.5;

  @override
  void didUpdateWidget(ReadingRulerOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Ligar a preferência mostra a régua na hora; desligar esconde.
    if (widget.enabled && !oldWidget.enabled) {
      _showRuler = true;
    } else if (!widget.enabled) {
      _showRuler = false;
    }
    if (!widget.followMouse) _lastInputWasMouse = false;
  }

  void _toggleRuler() => setState(() => _showRuler = !_showRuler);

  void _moveRuler(double deltaFraction) {
    _giveLeadToKeyboard();
    setState(() {
      _showRuler = true;
      _rulerFraction = (_rulerFraction + deltaFraction).clamp(0.0, 1.0);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    if (!widget.shortcutsEnabled) {
      // Sem Shortcuts: nenhuma tecla é interceptada (2.1.4).
      return _buildRulerStack(context);
    }

    // Shortcuts/Actions não criam nó de foco: os atalhos são resolvidos a
    // partir do elemento focado, sem autofocus e sem parada de Tab extra.
    return Shortcuts(
      shortcuts: <ShortcutActivator, Intent>{
        const SingleActivator(LogicalKeyboardKey.keyR, alt: true):
            const _ToggleReadingRulerIntent(),
        const SingleActivator(LogicalKeyboardKey.arrowDown, alt: true):
            const _MoveReadingRulerIntent(0.03),
        const SingleActivator(
          LogicalKeyboardKey.arrowDown,
          alt: true,
          shift: true,
        ): const _MoveReadingRulerIntent(0.12),
        const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true):
            const _MoveReadingRulerIntent(-0.03),
        const SingleActivator(
          LogicalKeyboardKey.arrowUp,
          alt: true,
          shift: true,
        ): const _MoveReadingRulerIntent(-0.12),
        const SingleActivator(LogicalKeyboardKey.home, alt: true):
            const _MoveReadingRulerIntent(-1),
        const SingleActivator(LogicalKeyboardKey.end, alt: true):
            const _MoveReadingRulerIntent(1),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _ToggleReadingRulerIntent:
              CallbackAction<_ToggleReadingRulerIntent>(
            onInvoke: (_) {
              _toggleRuler();
              return null;
            },
          ),
          _MoveReadingRulerIntent: CallbackAction<_MoveReadingRulerIntent>(
            onInvoke: (intent) {
              _moveRuler(intent.deltaFraction);
              return null;
            },
          ),
        },
        child: _buildRulerStack(context),
      ),
    );
  }

  Widget _buildRulerStack(BuildContext context) {
    return Stack(
      children: <Widget>[
        widget.child,
        if (_showRuler)
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final height = constraints.maxHeight;
                // IgnorePointer: a régua é só desenho. Nenhum evento de
                // ponteiro (clique, toque, arrastar, roda do mouse) é
                // interceptado — tudo chega ao conteúdo embaixo, sem
                // disputar a arena de gestos nem bloquear rolagem ou
                // botões de diálogo. O mouse é ouvido por uma rota
                // global (_followMouse), fora do hit test.
                return IgnorePointer(
                  key: const ValueKey<String>('reading-ruler-overlay'),
                  child: ExcludeSemantics(
                    child: CustomPaint(
                      painter: _ReadingRulerPainter(
                        rulerY: _rulerFraction * height,
                        color: Theme.of(context).colorScheme.primary,
                        bandHeight: MediaQuery.textScalerOf(context).scale(44),
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _ToggleReadingRulerIntent extends Intent {
  const _ToggleReadingRulerIntent();
}

class _MoveReadingRulerIntent extends Intent {
  const _MoveReadingRulerIntent(this.deltaFraction);
  final double deltaFraction;
}

class _ReadingRulerPainter extends CustomPainter {
  _ReadingRulerPainter({
    required this.rulerY,
    required this.color,
    required this.bandHeight,
  });

  final double rulerY;
  final Color color;

  /// Altura da faixa: cresce com o tamanho do texto, para as bordas não
  /// passarem por cima da linha que está sendo lida.
  final double bandHeight;

  @override
  void paint(Canvas canvas, Size size) {
    // Sem escurecer o resto da tela: escurecer cobre o indicador de foco
    // quando ele está fora da faixa (WCAG 2.4.11, foco não obscurecido).
    // A faixa é só um realce translúcido entre duas linhas guia; o
    // conteúdo fora dela continua com contraste total. Nada é desenhado no
    // meio: uma linha ali risca o texto que a régua ajuda a ler.
    final bandTop = (rulerY - bandHeight / 2).clamp(0.0, size.height);
    final bandBottom = (rulerY + bandHeight / 2).clamp(0.0, size.height);
    final bandPaint = Paint()
      ..color = color.withValues(alpha: 0.10)
      ..style = PaintingStyle.fill;
    canvas.drawRect(
      Rect.fromLTRB(0, bandTop, size.width, bandBottom),
      bandPaint,
    );

    final linePaint = Paint()
      ..color = color
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(0, bandTop), Offset(size.width, bandTop), linePaint);
    canvas.drawLine(
      Offset(0, bandBottom),
      Offset(size.width, bandBottom),
      linePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _ReadingRulerPainter oldDelegate) {
    return oldDelegate.rulerY != rulerY ||
        oldDelegate.color != color ||
        oldDelegate.bandHeight != bandHeight;
  }
}
