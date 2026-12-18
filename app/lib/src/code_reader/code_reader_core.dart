/// Núcleo do Acessilia Code Reader em Dart puro (sem Flutter).
///
/// Modelo, serializador semântico, motor de regras de fala, navegação da
/// árvore e síntese de earcons. Pode ser usado fora do app (servidor, CLI,
/// testes com `dart test`). A UI e os players de áudio ficam em
/// `code_reader.dart`.
library;

export 'audio/earcon_spec.dart';
export 'audio/earcon_synth.dart';
export 'enrich/semantic_enricher.dart';
export 'model/cst_node.dart';
export 'model/semantic_node.dart';
export 'model/source_range.dart';
export 'navigation/tree_navigator.dart';
export 'parser/json_cst_parser.dart';
export 'parser/syntax_parser.dart';
export 'semantic/code_language.dart';
export 'settings/code_reader_settings.dart';
export 'semantic/navigation_policy.dart';
export 'semantic/semantic_serializer.dart';
export 'speech/literal_verbalizer.dart';
export 'speech/rule_pack.dart';
export 'speech/speech_rule_engine.dart';
