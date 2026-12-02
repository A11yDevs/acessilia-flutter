import 'package:material_ui/material_ui.dart';

import 'src/data/api_service.dart';
import 'src/data/rfw_repository.dart';
import 'src/presentation/rfw_screen_page.dart';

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
  bool _highContrast = false;

  @override
  void dispose() {
    widget.repository.dispose();
    widget.apiService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
      ),
      home: RfwScreenPage(
        screenId: 'home',
        repository: widget.repository,
        apiService: widget.apiService,
        onHighContrastChanged: (enabled) {
          if (_highContrast != enabled) {
            setState(() => _highContrast = enabled);
          }
        },
      ),
    );
  }
}
