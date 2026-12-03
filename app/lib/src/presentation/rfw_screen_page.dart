import 'package:material_ui/material_ui.dart';
import 'package:rfw/formats.dart';
import 'package:rfw/rfw.dart';

import '../data/api_service.dart';
import '../data/rfw_repository.dart';
import '../rfw/acessilia_local_widgets.dart';

/// Page that fetches, caches, and renders a Remote Flutter Widgets screen.
class RfwScreenPage extends StatefulWidget {
  const RfwScreenPage({
    super.key,
    required this.screenId,
    required this.repository,
    this.queryParams = const <String, String>{},
    this.onHighContrastChanged,
    this.apiService,
  });

  final String screenId;
  final RfwRepository repository;
  final Map<String, String> queryParams;
  final ValueChanged<bool>? onHighContrastChanged;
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
  RfwFetchResult? _result;
  Object? _error;
  bool _isLoading = true;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _runtime = Runtime()
      ..update(_coreWidgetsName, createCoreWidgets())
      ..update(_materialWidgetsName, createMaterialWidgets())
      ..update(_accessibilityWidgetsName, createAcessiliaAccessibilityWidgets())
      ..update(_formWidgetsName, createAcessiliaFormWidgets());
    _loadScreen();
  }

  @override
  void dispose() {
    _runtime.dispose();
    super.dispose();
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
          if (key == 'highContrast' && value is bool) {
            widget.onHighContrastChanged?.call(value);
          }
        }
      case 'submit':
        final endpoint =
            arguments['endpoint'] as String? ?? '/api/v1/actions/submit';
        await _submitForm(endpoint);
    }
  }

  Future<void> _submitForm(String endpoint) async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);

    if (endpoint == '/api/v1/actions/login') {
      // Fluxo SDUI: submissão do formulário de login via ApiService.
      final email = (_formValues['email'] as String?) ?? '';
      final password = (_formValues['password'] as String?) ?? '';
      try {
        final result = await widget.apiService!.login(email, password);
        if (mounted) {
          if (result.ok) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Autenticação bem-sucedida.')),
            );
            // Navega para o dashboard autenticado com dados do usuário.
            _formValues.clear();
            await _navigateToDashboard(
              userName: result.userName ?? email.split('@').first,
              role: result.role,
            );
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(result.message ?? 'Credenciais inválidas.')),
            );
          }
        }
        setState(() => _isSubmitting = false);
        return;
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Falha no login: $error')),
          );
        }
        setState(() => _isSubmitting = false);
        return;
      }
    }

    try {
      final message = await widget.repository.submitForm(endpoint, _formValues);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      }
    } catch (error) {
      if (mounted) {
        final message = error is RfwSubmitException
            ? error.message
            : error is ArgumentError
                ? 'Endpoint de envio não permitido.'
                : 'Erro de conexão ao enviar dados ao servidor.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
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
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screen = _result?.screen;

    return Scaffold(
      appBar: AppBar(
        title: Text(screen?.title ?? 'Carregando...'),
      ),
      body: _buildBody(screen),
    );
  }

  Widget _buildBody(RfwScreenData? screen) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null || screen == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.cloud_off, size: 48),
              const SizedBox(height: 12),
              Text(
                _error == null
                    ? 'Erro ao carregar tela.'
                    : 'Não foi possível carregar a tela. Verifique a conexão e tente novamente.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _loadScreen,
                icon: const Icon(Icons.refresh),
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
        if (_isSubmitting) const LinearProgressIndicator(),
        Expanded(
          child: RemoteWidget(
            runtime: _runtime,
            data: _data,
            widget: const FullyQualifiedWidgetName(_mainName, 'root'),
            onEvent: _handleEvent,
          ),
        ),
      ],
    );
  }
}
