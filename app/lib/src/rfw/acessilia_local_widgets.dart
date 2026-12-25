import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:rfw/rfw.dart';

/// Widgets locais acessíveis para Remote Flutter Widgets (RFW).
///
/// Regras de acessibilidade seguidas aqui (não regredir):
///
/// 1. **Tab só para em elementos interativos.** Texto estático, cabeçalhos e
///    cards sem ação NÃO são focáveis: leitores de tela leem conteúdo estático
///    pela árvore de semântica (modo de navegação/leitura), não pela ordem de
///    Tab. Nada de [FocusableActionDetector] em volta de conteúdo estático.
/// 2. **Foco sempre visível.** Todo interativo mostra contorno forte
///    (3px, cor de alto contraste do tema) + realce de fundo ao receber foco
///    de teclado — ver [visibleFocusBorder] e os estilos abaixo.
/// 3. **Semântica sem duplicação.** Nunca envolver um [Text]/[ListTile] num
///    `Semantics(label: <mesmo texto>, container: true)`: isso faz o leitor de
///    tela anunciar o texto duas vezes. Rótulo explícito só quando ele difere
///    do texto visível, e nesse caso o filho é excluído da semântica.
/// 4. **Nada de `button: true` em contêiner com botões dentro.** Um card só é
///    botão se o card inteiro for a ação (onTap) e não houver interativos
///    internos competindo; nesse caso os filhos são excluídos da semântica
///    para o card ser anunciado uma única vez.
/// 5. **Estado nunca só por cor/ícone.** Ícones decorativos são excluídos da
///    semântica; ícones com significado têm rótulo textual; carregamento
///    mantém o rótulo do botão e anuncia "carregando".

/// Contorno de foco de teclado: grosso e em cor de alto contraste, visível
/// tanto no tema normal quanto no de alto contraste.
BorderSide visibleFocusBorder(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  return BorderSide(color: scheme.primary, width: 3);
}

/// Estilo de botão com foco de teclado inconfundível (contorno 3px + fundo
/// realçado), alvo mínimo de 48px de altura.
ButtonStyle accessibleButtonStyle(
  BuildContext context, {
  Size minimumSize = const Size(88, 48),
}) {
  final scheme = Theme.of(context).colorScheme;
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
        return scheme.primary.withValues(alpha: 0.18);
      }
      return null;
    }),
  );
}

/// Envolve um interativo desenhando um contorno forte quando ele (ou um
/// descendente) tem foco de teclado. Usado onde o widget interno não tem
/// estilo próprio de foco (ex.: card clicável via [InkWell]).
class VisibleFocusOutline extends StatefulWidget {
  const VisibleFocusOutline({super.key, required this.child, this.borderRadius});

  final Widget child;
  final BorderRadius? borderRadius;

  @override
  State<VisibleFocusOutline> createState() => _VisibleFocusOutlineState();
}

class _VisibleFocusOutlineState extends State<VisibleFocusOutline> {
  bool _hasFocus = false;

  @override
  Widget build(BuildContext context) {
    final radius = widget.borderRadius ?? BorderRadius.circular(12);
    // Focus apenas observa o foco dos descendentes (canRequestFocus: false):
    // ele NÃO cria uma parada de Tab extra.
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) => setState(() => _hasFocus = focused),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          border: _hasFocus
              ? Border.fromBorderSide(visibleFocusBorder(context))
              : null,
        ),
        child: widget.child,
      ),
    );
  }
}

/// Lê uma lista RFW `[esquerda, topo, direita, baixo]` (ou `[valor]`) como
/// [EdgeInsets]; retorna null se ausente/inválida.
EdgeInsets? _edgeInsetsFrom(Object? raw) {
  if (raw is num) return EdgeInsets.all(raw.toDouble());
  if (raw is List && raw.isNotEmpty && raw.every((e) => e is num)) {
    final values = raw.map((e) => (e as num).toDouble()).toList();
    if (values.length == 1) return EdgeInsets.all(values[0]);
    if (values.length >= 4) {
      return EdgeInsets.fromLTRB(values[0], values[1], values[2], values[3]);
    }
  }
  return null;
}

/// Biblioteca de widgets de acessibilidade (cabeçalhos, cards, textos).
LocalWidgetLibrary createAcessiliaAccessibilityWidgets() {
  return LocalWidgetLibrary(<String, LocalWidgetBuilder>{
    // Contêiner semântico genérico. Só adiciona semântica quando há algo a
    // dizer (rótulo/dica/cabeçalho/botão/região viva); caso contrário devolve
    // o filho puro, sem nó duplicado e sem parada de Tab.
    'AccessibleSemantics': (BuildContext context, DataSource source) {
      final label = source.v<String>(<Object>['label']);
      final hint = source.v<String>(<Object>['hint']);
      final isHeader = source.v<bool>(<Object>['isHeader']) ?? false;
      final level = (source.v<int>(<Object>['level']) ?? 2).clamp(1, 6);
      final isButton = source.v<bool>(<Object>['isButton']) ?? false;
      final liveRegion = source.v<bool>(<Object>['liveRegion']) ?? false;
      final child = source.child(<Object>['child']);

      if (label == null && hint == null && !isHeader && !isButton && !liveRegion) {
        return child;
      }
      // Com rótulo próprio, o filho sai da semântica para não duplicar a
      // leitura; sem rótulo, os filhos continuam legíveis normalmente.
      return Semantics(
        label: label,
        hint: hint,
        header: isHeader,
        headingLevel: isHeader ? level : null,
        button: isButton,
        liveRegion: liveRegion,
        container: label != null,
        explicitChildNodes: label == null,
        child: label != null ? ExcludeSemantics(child: child) : child,
      );
    },
    // Cabeçalho de seção. `level` (1–6) define o nível real do título para o
    // leitor de tela (h1–h6 na web); quando a tela não informa, o padrão é 2
    // (o título da página fica na AppBar). Não é focável por Tab.
    'SemanticHeader': (BuildContext context, DataSource source) {
      final text = source.v<String>(<Object>['text']) ?? '';
      final level = (source.v<int>(<Object>['level']) ?? 2).clamp(1, 6);
      final textTheme = Theme.of(context).textTheme;
      final TextStyle? style = switch (level) {
        1 => textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.bold),
        2 => textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold),
        3 => textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
        4 => textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
        5 => textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        _ => textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
      };
      // O Text já fornece o rótulo; só marcamos que é cabeçalho e o nível.
      return Semantics(
        header: true,
        headingLevel: level,
        child: Text(text, style: style),
      );
    },
    // Card de conteúdo. Sem onTap é só um contêiner visual: filhos legíveis,
    // nenhuma parada de Tab, nenhum `button: true`. Com onTap, o card inteiro
    // é UM botão (focável, Enter/Espaço, contorno de foco visível) anunciado
    // uma vez pelo rótulo — use apenas quando não houver botões dentro.
    'AccessibleCard': (BuildContext context, DataSource source) {
      final label = source.v<String>(<Object>['label']);
      final hint = source.v<String>(<Object>['hint']);
      final onTap = source.voidHandler(<Object>['onTap']);
      final elevation = source.v<double>(<Object>['elevation']) ?? 2;
      final margin = _edgeInsetsFrom(source.v<Object>(<Object>['margin']));
      final padding =
          _edgeInsetsFrom(source.v<Object>(<Object>['padding'])) ??
              const EdgeInsets.all(16);
      final content = Padding(
        padding: padding,
        child: source.child(<Object>['child']),
      );

      if (onTap == null) {
        final card = Card(
          elevation: elevation,
          margin: margin,
          clipBehavior: Clip.antiAlias,
          child: content,
        );
        if (label == null && hint == null) return card;
        // Rótulo de grupo sem esconder os filhos (sem duplicar leitura).
        return Semantics(
          label: label,
          hint: hint,
          explicitChildNodes: true,
          child: card,
        );
      }

      return VisibleFocusOutline(
        child: Card(
          elevation: elevation,
          margin: margin,
          clipBehavior: Clip.antiAlias,
          child: Semantics(
            button: true,
            label: label,
            hint: hint,
            onTap: onTap,
            // Sem rótulo explícito, os textos internos compõem o nome do
            // botão (MergeSemantics); com rótulo, eles são excluídos para
            // não serem lidos de novo fora do botão.
            child: label != null
                ? ExcludeSemantics(
                    child: InkWell(onTap: onTap, child: content),
                  )
                : MergeSemantics(
                    child: InkWell(onTap: onTap, child: content),
                  ),
          ),
        ),
      );
    },
    // Item de lista. O próprio ListTile já é focável/acionável quando tem
    // onTap e já anuncia título+subtítulo: não envolver em Semantics com o
    // mesmo texto. Rótulo/dica explícitos só substituem quando informados.
    'AccessibleListTile': (BuildContext context, DataSource source) {
      final title = source.v<String>(<Object>['title']) ?? '';
      final subtitle = source.v<String>(<Object>['subtitle']);
      final trailing = source.optionalChild(<Object>['trailing']);
      final leading = source.optionalChild(<Object>['leading']);
      final onTap = source.voidHandler(<Object>['onTap']);
      final enabled = source.v<bool>(<Object>['enabled']) ?? true;
      final label = source.v<String>(<Object>['label']);
      final hint = source.v<String>(<Object>['hint']);
      final selected = source.v<bool>(<Object>['selected']) ?? false;
      final scheme = Theme.of(context).colorScheme;

      Widget tile = ListTile(
        title: Text(title),
        subtitle: subtitle != null ? Text(subtitle) : null,
        leading: leading,
        trailing: trailing,
        onTap: enabled ? onTap : null,
        enabled: enabled,
        selected: selected,
        // Estado selecionado não é só cor: o ListTile anuncia "selected"
        // via semântica e ganha fundo + contorno.
        selectedTileColor: scheme.primaryContainer,
        focusColor: scheme.primary.withValues(alpha: 0.18),
        hoverColor: scheme.primary.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: selected
              ? BorderSide(color: scheme.primary, width: 2)
              : BorderSide.none,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        minLeadingWidth: 24,
        minVerticalPadding: 12,
      );
      tile = ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: tile,
      );
      if (onTap != null) {
        tile = VisibleFocusOutline(
          borderRadius: BorderRadius.circular(8),
          child: tile,
        );
      }
      if (label == null && hint == null) return tile;
      return Semantics(
        label: label,
        hint: hint,
        button: label != null && onTap != null,
        onTap: label != null && enabled ? onTap : null,
        explicitChildNodes: label == null,
        child: label != null ? ExcludeSemantics(child: tile) : tile,
      );
    },
    // Texto estático: legível pela semântica, nunca parada de Tab. Rótulo
    // alternativo (label) substitui o texto na leitura sem duplicar.
    'AccessibleText': (BuildContext context, DataSource source) {
      final text = source.v<String>(<Object>['text']) ?? '';
      final style = source.v<Map<String, dynamic>>(<Object>['style']);
      final label = source.v<String>(<Object>['label']);
      final hint = source.v<String>(<Object>['hint']);
      final isLiveRegion = source.v<bool>(<Object>['liveRegion']) ?? false;

      TextStyle? textStyle;
      if (style != null) {
        textStyle = TextStyle(
          fontSize: (style['fontSize'] as num?)?.toDouble(),
          fontWeight: style['fontWeight'] != null
              ? FontWeight.values.firstWhere(
                  (e) => e.toString() == 'FontWeight.${style['fontWeight']}',
                  orElse: () => FontWeight.normal,
                )
              : null,
          color: style['color'] != null
              ? Color(int.parse(style['color'].toString().replaceAll('#', '0xFF')))
              : null,
        );
      }

      final textWidget = Text(text, style: textStyle);
      if (label == null && hint == null && !isLiveRegion) return textWidget;
      return Semantics(
        label: label,
        hint: hint,
        liveRegion: isLiveRegion,
        child: label != null
            ? ExcludeSemantics(child: textWidget)
            : textWidget,
      );
    },
    // Ícone com significado: exige rótulo textual. Sem rótulo é decorativo e
    // sai da árvore de semântica (estado nunca só por ícone/cor).
    'AccessibleIcon': (BuildContext context, DataSource source) {
      final label = source.v<String>(<Object>['label']);
      final iconName = source.v<String>(<Object>['icon']) ?? '';
      final size = source.v<double>(<Object>['size']) ?? 24;
      final icon = Icon(_iconByName(iconName), size: size);
      if (label == null || label.isEmpty) {
        return ExcludeSemantics(child: icon);
      }
      return Semantics(label: label, image: true, child: icon);
    },
    // Indicador de carregamento sempre com rótulo anunciado.
    'AccessibleLoading': (BuildContext context, DataSource source) {
      final label = source.v<String>(<Object>['label']) ?? 'Carregando…';
      return Semantics(
        liveRegion: true,
        label: label,
        child: ExcludeSemantics(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const CircularProgressIndicator(semanticsLabel: 'Carregando'),
              const SizedBox(height: 12),
              Text(label),
            ],
          ),
        ),
      );
    },
  });
}

IconData _iconByName(String name) {
  return switch (name) {
    'check' || 'check_circle' => Icons.check_circle,
    'error' || 'warning' => Icons.warning_amber,
    'info' => Icons.info_outline,
    'play' => Icons.play_circle_outline,
    'pause' => Icons.pause_circle_outline,
    'download' => Icons.download_outlined,
    'upload' => Icons.upload_outlined,
    'book' || 'material' => Icons.menu_book_outlined,
    'course' || 'school' => Icons.school_outlined,
    'settings' => Icons.settings_outlined,
    'person' || 'user' => Icons.person_outline,
    'lock' => Icons.lock_outline,
    'refresh' => Icons.refresh,
    'arrow_forward' || 'next' => Icons.arrow_forward,
    'arrow_back' || 'back' => Icons.arrow_back,
    _ => Icons.circle_outlined,
  };
}

/// Biblioteca de widgets de formulário acessíveis (campos, interruptores,
/// botões, sliders) que emitem eventos estruturados para o cliente.
LocalWidgetLibrary createAcessiliaFormWidgets() {
  return LocalWidgetLibrary(<String, LocalWidgetBuilder>{
    // Campo de texto com rótulo visível persistente (labelText), dica,
    // erro associado ao campo, tipo de teclado e autofill corretos.
    // `kind`/`autofill` aceitos: email, password, name, username, phone,
    // number, multiline/text. Sem `kind`, infere de obscureText/label.
    'AccessibleTextField': (BuildContext context, DataSource source) {
      final label = source.v<String>(<Object>['label']) ?? '';
      final hint = source.v<String>(<Object>['hint']);
      final maxLines = source.v<int>(<Object>['maxLines']) ?? 1;
      final initialValue = source.v<String>(<Object>['initialValue']) ?? '';
      final obscureText = source.v<bool>(<Object>['obscureText']) ?? false;
      final onChanged = source.handler(
        <Object>['onChanged'],
        (HandlerTrigger trigger) =>
            (String value) => trigger(<String, Object>{'value': value}),
      );
      final onSubmitted = source.handler(
        <Object>['onSubmitted'],
        (HandlerTrigger trigger) =>
            (String value) => trigger(<String, Object>{'value': value}),
      );
      final errorText = source.v<String>(<Object>['errorText']);
      final helperText = source.v<String>(<Object>['helperText']);
      final enabled = source.v<bool>(<Object>['enabled']) ?? true;
      final required = source.v<bool>(<Object>['required']) ?? false;
      final kind = (source.v<String>(<Object>['kind']) ??
              source.v<String>(<Object>['autofill']) ??
              '')
          .toLowerCase();
      final prefixIcon = source.optionalChild(<Object>['prefixIcon']);
      final suffixIcon = source.optionalChild(<Object>['suffixIcon']);

      final lowerLabel = label.toLowerCase();
      final isEmail = kind == 'email' ||
          lowerLabel.contains('e-mail') ||
          lowerLabel.contains('email');
      final isPassword = obscureText ||
          kind == 'password' ||
          lowerLabel.contains('senha');
      final isName = kind == 'name' || lowerLabel.contains('nome');
      final isPhone = kind == 'phone' || lowerLabel.contains('telefone');

      final TextInputType keyboardType;
      final List<String>? autofillHints;
      if (isEmail) {
        keyboardType = TextInputType.emailAddress;
        autofillHints = const <String>[AutofillHints.email];
      } else if (isPassword) {
        keyboardType = TextInputType.visiblePassword;
        autofillHints = const <String>[AutofillHints.password];
      } else if (isName) {
        keyboardType = TextInputType.name;
        autofillHints = const <String>[AutofillHints.name];
      } else if (isPhone) {
        keyboardType = TextInputType.phone;
        autofillHints = const <String>[AutofillHints.telephoneNumber];
      } else if (kind == 'number') {
        keyboardType = TextInputType.number;
        autofillHints = null;
      } else if (maxLines > 1) {
        keyboardType = TextInputType.multiline;
        autofillHints = null;
      } else {
        keyboardType = TextInputType.text;
        autofillHints = null;
      }

      final scheme = Theme.of(context).colorScheme;
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: TextFormField(
          initialValue: initialValue,
          obscureText: isPassword,
          maxLines: isPassword ? 1 : maxLines,
          enabled: enabled,
          keyboardType: keyboardType,
          autofillHints: autofillHints,
          textInputAction:
              maxLines > 1 ? TextInputAction.newline : TextInputAction.next,
          autocorrect: !isEmail && !isPassword,
          enableSuggestions: !isPassword,
          decoration: InputDecoration(
            // Rótulo visível e persistente; obrigatório indicado em texto,
            // não só por cor/asterisco solto.
            labelText: required ? '$label (obrigatório)' : label,
            hintText: hint,
            helperText: helperText,
            errorText: errorText,
            border: const OutlineInputBorder(),
            // Foco de teclado inconfundível também no campo.
            focusedBorder: OutlineInputBorder(
              borderSide: BorderSide(color: scheme.primary, width: 3),
            ),
            prefixIcon: prefixIcon,
            suffixIcon: suffixIcon,
            filled: true,
            fillColor:
                scheme.surfaceContainerHighest.withValues(alpha: 0.5),
          ),
          onChanged: onChanged,
          onFieldSubmitted: onSubmitted,
          validator: (value) {
            final text = (value ?? '').trim();
            if (required && text.isEmpty) {
              return 'Preencha o campo $label.';
            }
            if (isEmail && text.isNotEmpty && !_looksLikeEmail(text)) {
              return 'Informe um e-mail válido, por exemplo nome@instituicao.br.';
            }
            return null;
          },
        ),
      );
    },
    // Interruptor: o SwitchListTile já anuncia título, subtítulo e estado
    // ligado/desligado; não envolver em Semantics duplicado.
    'AccessibleSwitchTile': (BuildContext context, DataSource source) {
      final title = source.v<String>(<Object>['title']) ?? '';
      final subtitle = source.v<String>(<Object>['subtitle']);
      final value = source.v<bool>(<Object>['value']) ?? false;
      final onChanged = source.handler(
        <Object>['onChanged'],
        (HandlerTrigger trigger) =>
            (bool next) => trigger(<String, Object>{'value': next}),
      );
      final enabled = source.v<bool>(<Object>['enabled']) ?? true;
      final scheme = Theme.of(context).colorScheme;

      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: SwitchListTile(
          title: Text(title),
          subtitle: subtitle != null ? Text(subtitle) : null,
          value: value,
          onChanged: enabled ? onChanged : null,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          dense: false,
          focusColor: scheme.primary.withValues(alpha: 0.18),
          hoverColor: scheme.primary.withValues(alpha: 0.08),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      );
    },
    // Botão: mantém o rótulo visível e anunciado durante o carregamento
    // (spinner + texto, nunca só spinner), com foco visível forte.
    'AccessibleButton': (BuildContext context, DataSource source) {
      final label = source.v<String>(<Object>['label']) ?? '';
      final hint = source.v<String>(<Object>['hint']);
      final onPressed = source.voidHandler(<Object>['onPressed']);
      final child = source.optionalChild(<Object>['child']);
      final enabled = source.v<bool>(<Object>['enabled']) ?? true;
      final variant = source.v<String>(<Object>['variant']) ?? 'elevated';
      final icon = source.optionalChild(<Object>['icon']);
      final isLoading = source.v<bool>(<Object>['isLoading']) ?? false;

      final Widget buttonChild = Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (isLoading) ...<Widget>[
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                semanticsLabel: 'Carregando',
              ),
            ),
            const SizedBox(width: 8),
          ] else if (icon != null) ...<Widget>[
            ExcludeSemantics(child: icon),
            const SizedBox(width: 8),
          ],
          // O rótulo nunca some: em loading ele continua visível/anunciado.
          if (child != null && label.isEmpty) child else Text(label),
        ],
      );

      final VoidCallback? action = enabled && !isLoading ? onPressed : null;
      final Widget button = switch (variant) {
        'outlined' => OutlinedButton(
            onPressed: action,
            style: accessibleButtonStyle(context),
            child: buttonChild,
          ),
        'text' => TextButton(
            onPressed: action,
            style: accessibleButtonStyle(
              context,
              minimumSize: const Size(64, 48),
            ),
            child: buttonChild,
          ),
        _ => ElevatedButton(
            onPressed: action,
            style: accessibleButtonStyle(context),
            child: buttonChild,
          ),
      };

      // O botão já anuncia o próprio rótulo; só acrescentamos dica/estado de
      // carregamento quando existem, sem duplicar o nome.
      if (hint == null && !isLoading) return button;
      return Semantics(
        hint: isLoading ? 'Carregando, aguarde' : hint,
        liveRegion: isLoading,
        child: button,
      );
    },
    // Slider com rótulo e valor anunciado em texto (não só posição/cor).
    'AccessibleSlider': (BuildContext context, DataSource source) {
      final label = source.v<String>(<Object>['label']) ?? '';
      final value = source.v<double>(<Object>['value']) ?? 0;
      final min = source.v<double>(<Object>['min']) ?? 0;
      final max = source.v<double>(<Object>['max']) ?? 1;
      final divisions = source.v<int>(<Object>['divisions']);
      final unit = source.v<String>(<Object>['unit']) ?? '';
      final onChanged = source.handler(
        <Object>['onChanged'],
        (HandlerTrigger trigger) =>
            (double next) => trigger(<String, Object>{'value': next}),
      );
      final valueText = '${value.round()}$unit';
      // O Slider anuncia o valor (semanticFormatterCallback); aqui só o
      // nome do controle, para não duplicar a leitura do valor.
      return Semantics(
        label: label.isEmpty ? null : label,
        child: Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          label: valueText,
          semanticFormatterCallback: (_) => valueText,
          onChanged: onChanged,
        ),
      );
    },
  });
}

bool _looksLikeEmail(String text) {
  final at = text.indexOf('@');
  return at > 0 &&
      at < text.length - 1 &&
      text.indexOf('.', at) > at + 1 &&
      !text.contains(' ');
}
