import 'package:flutter/widgets.dart';
import 'package:rfw/rfw.dart';

import 'ui/code_navigator.dart';

/// Biblioteca local de RFW `acessilia.code`, registrada no Runtime ao lado de
/// `acessilia.accessibility` e `acessilia.forms`. Mantém o app 100% SDUI: a
/// tela `code_reader` vem do servidor em `.rfwtxt` e usa este widget.
///
/// ```
/// import acessilia.code;
/// widget root = CodeNavigator(source: data.code.source, title: data.code.title);
/// ```
LocalWidgetLibrary createAcessiliaCodeWidgets() {
  return LocalWidgetLibrary(<String, LocalWidgetBuilder>{
    'CodeNavigator': (BuildContext context, DataSource source) {
      final code = source.v<String>(<Object>['source']) ?? '';
      return CodeNavigator(
        // A chave recria o leitor quando o servidor manda outro código.
        key: ValueKey<int>(code.hashCode),
        source: code,
        title: source.v<String>(<Object>['title']) ?? 'código',
        locale: source.v<String>(<Object>['locale']) ?? 'pt-BR',
      );
    },
  });
}
