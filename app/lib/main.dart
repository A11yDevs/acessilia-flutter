import 'package:material_ui/material_ui.dart';

import 'src/data/rfw_repository.dart';
import 'src/presentation/rfw_screen_page.dart';

void main() {
  runApp(AcessiliaApp());
}

/// Root Flutter application powered by Remote Flutter Widgets (RFW).
class AcessiliaApp extends StatelessWidget {
  AcessiliaApp({super.key, RfwRepository? repository})
      : _repository = repository ?? RfwRepository();

  final RfwRepository _repository;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Acessilia RFW',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0B57D0),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      home: RfwScreenPage(
        screenId: 'home',
        repository: _repository,
      ),
    );
  }
}
