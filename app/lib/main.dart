import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'src/data/api_service.dart';
import 'src/data/rfw_repository.dart';
import 'src/presentation/rfw_screen_page.dart';

// Build version: 2026-12-13-windows-build
void main() {
  runApp(AcessiliaApp());
}

class AcessiliaApp extends StatefulWidget {
  AcessiliaApp({super.key, RfwRepository? repository})
      : repository = repository ?? RfwRepository(),
        apiService = ApiService();

  final RfwRepository repository;
  final ApiService apiService;

  @override
  State<AcessiliaApp> createState() => _AcessiliaAppState();
}

class _AcessiliaAppState extends State<AcessiliaApp> {
  // Accessibility preferences
  bool _highContrast = false;
  double _fontSize = 16.0;
  bool _dyslexiaFont = false;
  bool _readingRuler = false;
  String _contrastMode = 'normal';
  String _preferredDownloadFormat = 'HTML';

  // User ID for loading preferences
  String? _userId;

  @override
  void initState() {
    super.initState();
    _loadAccessibilityPreferences();
  }

  @override
  void dispose() {
    widget.repository.dispose();
    widget.apiService.dispose();
    super.dispose();
  }

  Future<void> _loadAccessibilityPreferences() async {
    // First load from local cache (SharedPreferences) for instant UI
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _highContrast = prefs.getBool('highContrast') ?? false;
      _fontSize = (prefs.getDouble('fontSize') ?? 16.0).clamp(12.0, 28.0);
      _dyslexiaFont = prefs.getBool('dyslexiaFont') ?? false;
      _readingRuler = prefs.getBool('readingRuler') ?? false;
      _contrastMode = prefs.getString('contrastMode') ?? 'normal';
      _preferredDownloadFormat = prefs.getString('preferredDownloadFormat') ?? 'HTML';
      _userId = prefs.getString('acessilia_user_id');
    });

    // Then try to load from server if user is logged in
    if (_userId != null && _userId!.isNotEmpty) {
      try {
        final serverPrefs = await widget.apiService.getPreferences(_userId!);
        if (mounted) {
          setState(() {
            _highContrast = serverPrefs.contrastMode == 'high';
            _fontSize = serverPrefs.fontSize.toDouble().clamp(12.0, 28.0);
            _dyslexiaFont = serverPrefs.dyslexiaFont;
            _preferredDownloadFormat = serverPrefs.preferredDownloadFormat;
            _contrastMode = serverPrefs.contrastMode;
          });
          // Cache server preferences locally
          await _cachePreferencesLocally();
        }
      } catch (_) {
        // Silent fail - keep local preferences
      }
    }
  }

  Future<void> _cachePreferencesLocally() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('highContrast', _highContrast);
    await prefs.setDouble('fontSize', _fontSize);
    await prefs.setBool('dyslexiaFont', _dyslexiaFont);
    await prefs.setBool('readingRuler', _readingRuler);
    await prefs.setString('contrastMode', _contrastMode);
    await prefs.setString('preferredDownloadFormat', _preferredDownloadFormat);
  }

  Future<void> _onHighContrastChanged(bool enabled) async {
    if (_highContrast != enabled) {
      setState(() => _highContrast = enabled);
      await _cachePreferencesLocally();
    }
  }


  @override
  Widget build(BuildContext context) {
    // Apply dyslexia font if enabled
    final textTheme = _dyslexiaFont
        ? ThemeData.light().textTheme.apply(
            fontFamily: 'OpenDyslexic',
            fontSizeFactor: _fontSize / 16.0,
          )
        : ThemeData.light().textTheme.apply(
            fontSizeFactor: _fontSize / 16.0,
          );

    return MaterialApp(
      title: 'Acessilia RFW',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: _highContrast
            ? ColorScheme.highContrastLight(primary: const Color(0xFF0B57D0))
            : ColorScheme.fromSeed(
                seedColor: const Color(0xFF0B57D0),
                brightness: Brightness.light,
              ),
        useMaterial3: true,
        textTheme: textTheme,
        // Apply font size scaling globally
        visualDensity: VisualDensity.adaptivePlatformDensity,
      ),
      home: _ReadingRulerOverlay(
        enabled: _readingRuler,
        child: RfwScreenPage(
          screenId: 'home',
          repository: widget.repository,
          apiService: widget.apiService,
          onHighContrastChanged: _onHighContrastChanged,
        ),
      ),
    );
  }
}

/// Overlay widget that shows a reading ruler (horizontal line) to help focus on text lines.
class _ReadingRulerOverlay extends StatefulWidget {
  const _ReadingRulerOverlay({
    required this.enabled,
    required this.child,
  });

  final bool enabled;
  final Widget child;

  @override
  State<_ReadingRulerOverlay> createState() => _ReadingRulerOverlayState();
}

class _ReadingRulerOverlayState extends State<_ReadingRulerOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Offset _rulerPosition = Offset.zero;
  bool _showRuler = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 150),
      vsync: this,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggleRuler() {
    setState(() {
      _showRuler = !_showRuler;
    });
    if (_showRuler) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return widget.child;
    }

    return Stack(
      children: [
        widget.child,
        // Keyboard shortcut listener for Alt+R to toggle reading ruler
        FocusableActionDetector(
          autofocus: true,
          shortcuts: <LogicalKeySet, Intent>{
            LogicalKeySet(LogicalKeyboardKey.alt, LogicalKeyboardKey.keyR):
                const _ToggleReadingRulerIntent(),
          },
          actions: <Type, Action<Intent>>{
            _ToggleReadingRulerIntent: CallbackAction<_ToggleReadingRulerIntent>(
              onInvoke: (_) => _toggleRuler(),
            ),
          },
          child: const SizedBox.shrink(),
        ),
        // Reading ruler overlay
        if (_showRuler)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanUpdate: (details) {
                setState(() {
                  _rulerPosition = Offset(
                    _rulerPosition.dx,
                    (_rulerPosition.dy + details.delta.dy)
                        .clamp(0.0, MediaQuery.of(context).size.height - 2),
                  );
                });
              },
              onTap: _toggleRuler,
              child: CustomPaint(
                painter: _ReadingRulerPainter(
                  rulerY: _rulerPosition.dy,
                  color: Theme.of(context).colorScheme.primary,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
      ],
    );
  }
}

class _ToggleReadingRulerIntent extends Intent {
  const _ToggleReadingRulerIntent();
}

class _ReadingRulerPainter extends CustomPainter {
  _ReadingRulerPainter({
    required this.rulerY,
    required this.color,
  });

  final double rulerY;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.3)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;

    // Draw horizontal ruler line
    canvas.drawLine(
      Offset(0, rulerY),
      Offset(size.width, rulerY),
      paint,
    );

    // Draw semi-transparent overlay above and below ruler
    final fillPaint = Paint()
      ..color = color.withValues(alpha: 0.05)
      ..style = PaintingStyle.fill;

    // Area above ruler
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, rulerY),
      fillPaint,
    );

    // Area below ruler (2px height ruler)
    canvas.drawRect(
      Rect.fromLTWH(0, rulerY + 2, size.width, size.height - rulerY - 2),
      fillPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _ReadingRulerPainter oldDelegate) {
    return oldDelegate.rulerY != rulerY || oldDelegate.color != color;
  }
}