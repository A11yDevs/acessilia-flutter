import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show DragStartBehavior;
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
  const VisibleFocusOutline({
    super.key,
    required this.child,
    this.borderRadius,
  });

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

/// Controle acionável com nome próprio (botão-cabeçalho, item de
/// lista rotulado): UM nó semântico com nome, papel de botão, ação de
/// toque e, quando pedido, cabeçalho (`headingLevel`), com o
/// controle interno fora da semântica para o título não ser
/// anunciado duas vezes. Excluir o controle interno, porém, desliga
/// o foco semântico dele: sem religar, o Tab pousava no controle e o
/// leitor de tela ficava silencioso (o nó nomeado nunca ganhava
/// `isFocused`). Aqui o nó de foco de teclado é do wrapper e
/// alimenta o `focused`/`focusable` do nó nomeado; no sentido
/// inverso, a ação semântica de foco (`onFocus`, leitor de tela
/// pousando no nó) pede o foco de teclado ao controle, para
/// Enter/Espaço agirem no mesmo elemento que o leitor anunciou.
class _FocusLinkedControl extends StatefulWidget {
  const _FocusLinkedControl({
    required this.label,
    required this.hint,
    required this.headingLevel,
    required this.enabled,
    required this.liveRegion,
    required this.selected,
    required this.onTap,
    required this.buildControl,
  });

  final String label;
  final String? hint;

  /// Nível de cabeçalho do nó, ou null se ele não é cabeçalho.
  final int? headingLevel;
  final bool enabled;
  final bool liveRegion;

  /// Estado selecionado (item de lista), ou null se não se aplica.
  final bool? selected;
  final VoidCallback? onTap;
  final Widget Function(FocusNode focusNode) buildControl;

  @override
  State<_FocusLinkedControl> createState() => _FocusLinkedControlState();
}

class _FocusLinkedControlState extends State<_FocusLinkedControl> {
  final FocusNode _focusNode = FocusNode();
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_syncFocused);
  }

  void _syncFocused() {
    if (!mounted || _focused == _focusNode.hasFocus) return;
    setState(() => _focused = _focusNode.hasFocus);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_syncFocused);
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      header: widget.headingLevel != null,
      headingLevel: widget.headingLevel,
      button: true,
      label: widget.label,
      hint: widget.hint,
      liveRegion: widget.liveRegion,
      enabled: widget.enabled,
      selected: widget.selected,
      // Desabilitado não é parada de Tab nem de leitor: sem
      // focusable/focused, como o controle interno desabilitado.
      focusable: widget.enabled,
      focused: widget.enabled ? _focused : null,
      onTap: widget.onTap,
      onFocus: widget.enabled ? _focusNode.requestFocus : null,
      child: ExcludeSemantics(child: widget.buildControl(_focusNode)),
    );
  }
}

/// Número RFW (int ou double) no caminho [key]; null se ausente ou de
/// outro tipo. `v<T>` só aceita int|double|bool|String E o tipo precisa
/// bater com o valor enviado: um `16` (int) lido com `v<double>` volta
/// null, e `v<Object>`/`v<Map>` disparam a asserção do RFW e derrubam a
/// tela inteira. Valor composto (lista/mapa) se lê campo a campo pelo
/// caminho de chaves, com [DataSource.isList]/[DataSource.isMap]/
/// [DataSource.length] para saber o formato antes.
double? _rfwNumber(DataSource source, List<Object> key) {
  return source.v<double>(key) ?? source.v<int>(key)?.toDouble();
}

/// [EdgeInsets] de um argumento RFW [name], nos formatos que a tela pode
/// enviar: número (`margin: 12.0`), lista (`[todos]`, `[horizontal,
/// vertical]` ou `[esquerda, topo, direita, baixo]`, como o `padding`
/// do core.widgets) ou mapa (`{all: ...}`, `{horizontal: ..., vertical:
/// ...}`, `{left: ..., top: ..., right: ..., bottom: ...}`).
/// Null se ausente ou inválido.
EdgeInsets? _edgeInsetsFromSource(DataSource source, String name) {
  final single = _rfwNumber(source, <Object>[name]);
  if (single != null) return EdgeInsets.all(single);
  if (source.isList(<Object>[name])) {
    final values = <double>[];
    for (var i = 0; i < source.length(<Object>[name]); i++) {
      final value = _rfwNumber(source, <Object>[name, i]);
      if (value == null) return null;
      values.add(value);
    }
    return switch (values.length) {
      1 => EdgeInsets.all(values[0]),
      2 => EdgeInsets.symmetric(horizontal: values[0], vertical: values[1]),
      4 => EdgeInsets.fromLTRB(values[0], values[1], values[2], values[3]),
      _ => null,
    };
  }
  if (source.isMap(<Object>[name])) {
    double? side(String key) => _rfwNumber(source, <Object>[name, key]);
    final all = side('all');
    if (all != null) return EdgeInsets.all(all);
    final horizontal = side('horizontal');
    final vertical = side('vertical');
    final left = side('left');
    final top = side('top');
    final right = side('right');
    final bottom = side('bottom');
    if (horizontal == null &&
        vertical == null &&
        left == null &&
        top == null &&
        right == null &&
        bottom == null) {
      return null;
    }
    return EdgeInsets.fromLTRB(
      left ?? horizontal ?? 0,
      top ?? vertical ?? 0,
      right ?? horizontal ?? 0,
      bottom ?? vertical ?? 0,
    );
  }
  return null;
}

/// Cor de um mapa de estilo RFW (`style: {color: ...}`): inteiro ARGB
/// (convenção do core.material) ou texto hexadecimal `#RRGGBB`/
/// `#AARRGGBB`. Null se ausente ou inválida — nunca lança.
Color? _rfwStyleColor(DataSource source) {
  final argb = source.v<int>(<Object>['style', 'color']);
  if (argb != null) return Color(argb);
  final hex = source
      .v<String>(<Object>['style', 'color'])
      ?.trim()
      .replaceFirst('#', '');
  if (hex == null || hex.isEmpty) return null;
  final value = int.tryParse(hex, radix: 16);
  if (value == null) return null;
  return switch (hex.length) {
    6 => Color(0xFF000000 | value),
    8 => Color(value),
    _ => null,
  };
}

/// Registro de um campo de formulário montado na tela.
///
/// Permite ao cliente validar todos os campos antes do submit, associar o
/// erro ao campo (via `errorText` do [TextFormField]) e mover o foco para o
/// primeiro campo inválido, na ordem em que os campos aparecem na tela.
class AcessiliaFormFieldRegistration {
  AcessiliaFormFieldRegistration({
    required this.label,
    required this.focusNode,
    required this.validate,
    this.isPassword = false,
    this.isEmail = false,
  });

  /// Rótulo visível do campo (sem o sufixo "(obrigatório)").
  String label;

  /// Tipo real do campo (kind/obscureText), para focar senha/e-mail
  /// mesmo quando o rótulo da tela remota usa outra palavra.
  bool isPassword;
  bool isEmail;

  final FocusNode focusNode;

  /// Valida o valor atual do campo; retorna a mensagem de erro ou null.
  String? Function() validate;
}

/// Conjunto dos campos de formulário da tela atual, em ordem de montagem
/// (que é a ordem visual/de leitura da tela remota).
class AcessiliaFormRegistry {
  final List<AcessiliaFormFieldRegistration> _fields =
      <AcessiliaFormFieldRegistration>[];

  bool get hasFields => _fields.isNotEmpty;

  void register(AcessiliaFormFieldRegistration field) {
    if (!_fields.contains(field)) _fields.add(field);
  }

  void unregister(AcessiliaFormFieldRegistration field) {
    _fields.remove(field);
  }

  /// Campos inválidos agora, na ordem da tela, com suas mensagens.
  List<({AcessiliaFormFieldRegistration field, String error})>
  get invalidFields {
    final result = <({AcessiliaFormFieldRegistration field, String error})>[];
    for (final field in _fields) {
      final error = field.validate();
      if (error != null) result.add((field: field, error: error));
    }
    return result;
  }

  /// Move o foco para o primeiro campo cujo rótulo contém [needle]
  /// (ex.: "senha" após falha de login). Retorna se encontrou.
  bool focusFieldContaining(String needle) {
    final target = needle.toLowerCase();
    for (final field in _fields) {
      if (field.label.toLowerCase().contains(target)) {
        field.focusNode.requestFocus();
        return true;
      }
    }
    return false;
  }

  /// Foco no campo de senha (por tipo, com o rótulo como reserva):
  /// após senha errada, a pessoa cai direto onde precisa corrigir.
  bool focusPasswordField() {
    for (final field in _fields) {
      if (field.isPassword) {
        field.focusNode.requestFocus();
        return true;
      }
    }
    return focusFieldContaining('senha') || focusFieldContaining('password');
  }

  /// Foco no campo de e-mail (por tipo, com o rótulo como reserva;
  /// "Email" sem hífen também é encontrado).
  bool focusEmailField() {
    for (final field in _fields) {
      if (field.isEmail) {
        field.focusNode.requestFocus();
        return true;
      }
    }
    return focusFieldContaining('e-mail') || focusFieldContaining('email');
  }
}

/// Escopo que liga os campos locais ao formulário da página: registro para
/// validação/foco e pedido de submit (Enter no campo de senha do login).
class AcessiliaFormScope extends InheritedWidget {
  const AcessiliaFormScope({
    super.key,
    required this.registry,
    this.onSubmitRequested,
    required super.child,
  });

  final AcessiliaFormRegistry registry;

  /// Chamado quando um campo pede o envio do formulário (Enter em campo de
  /// senha ou com `submitOnEnter: true`) sem `onSubmitted` próprio da tela.
  final VoidCallback? onSubmitRequested;

  static AcessiliaFormScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<AcessiliaFormScope>();
  }

  @override
  bool updateShouldNotify(AcessiliaFormScope oldWidget) {
    return registry != oldWidget.registry ||
        onSubmitRequested != oldWidget.onSubmitRequested;
  }
}

/// `core.widgets` do RFW com o `ListView` substituído.
///
/// O ListView do RFW é um `ListView.builder`: os filhos só são
/// resolvidos durante o layout do sliver, e resolver um filho que lê
/// `data.*` assina a fonte de dados e chama `setState` num ancestral
/// no meio do build/layout — "setState() or markNeedsBuild() called
/// during build" em toda tela SDUI cuja lista usa dados (dashboard,
/// materiais, cursos...). Aqui os filhos são resolvidos de uma vez,
/// durante o build, como numa Column: a lista continua rolando igual
/// (as telas têm dezenas de itens, não milhares) e nenhum filho é
/// construído durante o layout.
LocalWidgetLibrary createAcessiliaCoreWidgets() {
  return LocalWidgetLibrary(<String, LocalWidgetBuilder>{
    ...createCoreWidgets().widgets,
    'ListView': (BuildContext context, DataSource source) {
      return ListView(
        scrollDirection:
            ArgumentDecoders.enumValue<Axis>(Axis.values, source, <Object>[
              'scrollDirection',
            ]) ??
            Axis.vertical,
        reverse: source.v<bool>(<Object>['reverse']) ?? false,
        primary: source.v<bool>(<Object>['primary']),
        shrinkWrap: source.v<bool>(<Object>['shrinkWrap']) ?? false,
        padding: ArgumentDecoders.edgeInsets(source, <Object>['padding']),
        itemExtent: _rfwNumber(source, <Object>['itemExtent']),
        prototypeItem: source.optionalChild(<Object>['prototypeItem']),
        clipBehavior:
            ArgumentDecoders.enumValue<Clip>(Clip.values, source, <Object>[
              'clipBehavior',
            ]) ??
            Clip.hardEdge,
        addAutomaticKeepAlives:
            source.v<bool>(<Object>['addAutomaticKeepAlives']) ?? true,
        addRepaintBoundaries:
            source.v<bool>(<Object>['addRepaintBoundaries']) ?? true,
        addSemanticIndexes:
            source.v<bool>(<Object>['addSemanticIndexes']) ?? true,
        cacheExtent: _rfwNumber(source, <Object>['cacheExtent']),
        semanticChildCount: source.v<int>(<Object>['semanticChildCount']),
        dragStartBehavior:
            ArgumentDecoders.enumValue<DragStartBehavior>(
              DragStartBehavior.values,
              source,
              <Object>['dragStartBehavior'],
            ) ??
            DragStartBehavior.start,
        keyboardDismissBehavior:
            ArgumentDecoders.enumValue<ScrollViewKeyboardDismissBehavior>(
              ScrollViewKeyboardDismissBehavior.values,
              source,
              <Object>['keyboardDismissBehavior'],
            ) ??
            ScrollViewKeyboardDismissBehavior.manual,
        restorationId: source.v<String>(<Object>['restorationId']),
        children: source.childList(<Object>['children']),
      );
    },
  });
}

/// `core.material` do RFW com os botões substituídos pelos do
/// package:flutter/material do app.
///
/// Os botões do RFW vêm do package:material_ui, que procura o tema
/// dele — inexistente aqui — e cai no esquema padrão claro/roxo:
/// no tema escuro do app, OutlinedButton/TextButton das telas SDUI
/// ficavam com contraste 2,88:1 (WCAG pede 4,5:1) e fora da marca.
/// Com os botões do app, eles seguem o tema (claro/escuro/alto
/// contraste) e ganham o estilo acessível (alvo de 48px e contorno
/// de foco de 3px).
LocalWidgetLibrary createAcessiliaMaterialWidgets() {
  LocalWidgetBuilder button(
    Widget Function({
      required VoidCallback? onPressed,
      required VoidCallback? onLongPress,
      required bool autofocus,
      required Clip clipBehavior,
      required ButtonStyle style,
      required Widget child,
    })
    build,
  ) {
    return (BuildContext context, DataSource source) {
      return build(
        onPressed: source.voidHandler(<Object>['onPressed']),
        onLongPress: source.voidHandler(<Object>['onLongPress']),
        autofocus: source.v<bool>(<Object>['autofocus']) ?? false,
        clipBehavior:
            ArgumentDecoders.enumValue<Clip>(Clip.values, source, <Object>[
              'clipBehavior',
            ]) ??
            Clip.none,
        style: accessibleButtonStyle(context),
        child: source.child(<Object>['child']),
      );
    };
  }

  return LocalWidgetLibrary(<String, LocalWidgetBuilder>{
    ...createMaterialWidgets().widgets,
    'ElevatedButton': button(
      ({
        required onPressed,
        required onLongPress,
        required autofocus,
        required clipBehavior,
        required style,
        required child,
      }) => ElevatedButton(
        onPressed: onPressed,
        onLongPress: onLongPress,
        autofocus: autofocus,
        clipBehavior: clipBehavior,
        style: style,
        child: child,
      ),
    ),
    'OutlinedButton': button(
      ({
        required onPressed,
        required onLongPress,
        required autofocus,
        required clipBehavior,
        required style,
        required child,
      }) => OutlinedButton(
        onPressed: onPressed,
        onLongPress: onLongPress,
        autofocus: autofocus,
        clipBehavior: clipBehavior,
        style: style,
        child: child,
      ),
    ),
    'TextButton': button(
      ({
        required onPressed,
        required onLongPress,
        required autofocus,
        required clipBehavior,
        required style,
        required child,
      }) => TextButton(
        onPressed: onPressed,
        onLongPress: onLongPress,
        autofocus: autofocus,
        clipBehavior: clipBehavior,
        style: style,
        child: child,
      ),
    ),
  });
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

      if (label == null &&
          hint == null &&
          !isHeader &&
          !isButton &&
          !liveRegion) {
        return child;
      }
      // Com rótulo próprio, o filho sai da semântica para não duplicar a
      // leitura; sem rótulo, os filhos continuam legíveis normalmente.
      // Cabeçalho sem rótulo ganha contêiner próprio e funde o texto
      // do filho nele: sem contêiner, o cabeçalho fundia no nó do
      // card ancestral e anunciava o card inteiro como título.
      final mergeChildIntoHeader = label == null && isHeader;
      return Semantics(
        label: label,
        hint: hint,
        header: isHeader,
        headingLevel: isHeader ? level : null,
        button: isButton,
        liveRegion: liveRegion,
        container: label != null || mergeChildIntoHeader,
        explicitChildNodes: label == null && !mergeChildIntoHeader,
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
      // O Text fornece o rótulo, fundido neste contêiner: sem
      // `container: true`, um cabeçalho dentro de um card fundia no
      // nó do card e o leitor anunciava o card inteiro (título,
      // status, comentário) como se fosse o título.
      return Semantics(
        container: true,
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
      final elevation = _rfwNumber(source, <Object>['elevation']) ?? 2;
      // margin/padding são compostos (número, lista ou mapa): ler pelo
      // caminho de chaves, nunca v<Object> (asserção do RFW).
      final margin = _edgeInsetsFromSource(source, 'margin');
      final padding =
          _edgeInsetsFromSource(source, 'padding') ?? const EdgeInsets.all(16);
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
          // Com rótulo explícito, os textos internos são excluídos para
          // não serem lidos de novo fora do botão. Sem rótulo, o nome
          // vem do texto interno: `container: true` (o mesmo padrão do
          // ButtonStyleButton) funde nome, papel de botão, foco e ação
          // de toque num nó só. MergeSemantics aqui duplicava: o nó
          // focável do InkWell não funde e sobrava um segundo nó com o
          // mesmo nome, sem papel de botão.
          child: label != null
              ? Semantics(
                  button: true,
                  label: label,
                  hint: hint,
                  onTap: onTap,
                  child: ExcludeSemantics(
                    child: InkWell(onTap: onTap, child: content),
                  ),
                )
              : Semantics(
                  container: true,
                  button: true,
                  hint: hint,
                  child: InkWell(onTap: onTap, child: content),
                ),
        ),
      );
    },
    // Item de lista. O próprio ListTile já é focável/acionável quando tem
    // onTap e já anuncia título+subtítulo+trailing fundidos num nó só:
    // não envolver em Semantics com o mesmo texto. Rótulo/dica explícitos
    // só substituem quando informados (com rótulo, o texto interno —
    // trailing incluso — sai da árvore: quem manda rótulo inclui nele o
    // status/data).
    //
    // `headingLevel` (listas longas, até 200 itens: materiais, fila de
    // revisão, notificações, jobs): o título do item vira cabeçalho
    // navegável daquele nível (a tela manda 3, abaixo do H2 da seção),
    // para o leitor de tela pular de item em item pela navegação por
    // cabeçalhos em vez de ler a lista inteira em sequência. Num item
    // estático o título é um nó de cabeçalho próprio e subtítulo/
    // trailing são nós de texto seguintes (sem fundir tudo no
    // cabeçalho e sem repetir o título). Num item acionável o nó
    // fundido do ListTile acumula cabeçalho+botão: separar o título
    // esconderia a ação ou duplicaria a leitura.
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
      final headingLevel = (source.v<int>(<Object>['headingLevel']) ?? 0).clamp(
        0,
        6,
      );
      final scheme = Theme.of(context).colorScheme;

      if (headingLevel > 0 && onTap == null) {
        // Item estático com título-cabeçalho: layout próprio porque o
        // ListTile funde título+subtítulo+trailing num nó só (o
        // cabeçalho anunciaria o item inteiro). Visual equivalente:
        // título em destaque, subtítulo e trailing abaixo, leading
        // decorativo fora da semântica, alvo/altura mínima de 48px.
        final content = ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Container(
            decoration: selected
                ? BoxDecoration(
                    color: scheme.primaryContainer,
                    border: Border.all(color: scheme.primary, width: 2),
                    borderRadius: BorderRadius.circular(8),
                  )
                : null,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (leading != null) ...<Widget>[
                  ExcludeSemantics(child: leading),
                  const SizedBox(width: 16),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      // Contêineres próprios em cada texto: o card
                      // ancestral funde a semântica dos filhos num nó
                      // só, e sem contêiner o cabeçalho anunciaria
                      // título+subtítulo+trailing juntos.
                      Semantics(
                        container: true,
                        header: true,
                        headingLevel: headingLevel,
                        child: Text(
                          title,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (subtitle != null && subtitle.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 4),
                        Semantics(container: true, child: Text(subtitle)),
                      ],
                      if (trailing != null) ...<Widget>[
                        const SizedBox(height: 4),
                        Semantics(container: true, child: trailing),
                      ],
                      if (selected) ...<Widget>[
                        const SizedBox(height: 4),
                        // Selecionado não é só cor/fundo: texto também.
                        Semantics(
                          container: true,
                          child: const Text('Selecionado'),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
        if (label == null && hint == null) return content;
        return Semantics(
          container: label != null,
          label: label,
          hint: hint,
          // Com rótulo próprio ele É o cabeçalho (o conteúdo interno
          // sai da árvore, como no tile comum); sem rótulo, só a dica
          // acompanha e os filhos continuam legíveis.
          header: label != null,
          headingLevel: label != null ? headingLevel : null,
          explicitChildNodes: label == null,
          child: label != null ? ExcludeSemantics(child: content) : content,
        );
      }

      // O foco de teclado é parâmetro porque, no item rotulado, quem
      // o recebe é o wrapper semântico nomeado (_FocusLinkedControl):
      // o ListTile interno fica fora da semântica e, sem religar, o
      // Tab pousava nele em silêncio para o leitor de tela.
      Widget buildTile(FocusNode? focusNode) {
        Widget tile = ListTile(
          focusNode: focusNode,
          title: Text(title),
          subtitle: subtitle != null ? Text(subtitle) : null,
          // Leading é ícone decorativo nas telas do servidor (ex.:
          // notificações): excluído para não entrar na árvore sem nome.
          // Trailing NÃO é excluído: o servidor põe ali status/data
          // reais (matrícula, solicitação, processamento, data da
          // notificação) e o ListTile funde título+subtítulo+trailing
          // num nó só — excluir fazia esse texto nunca ser falado.
          // Ícone decorativo no trailing continua fora: Icon sem
          // semanticLabel não cria nó; ícone rotulado funde o rótulo,
          // que é o comportamento certo. Interativo no trailing não é
          // suportado: fundiria no nó do item.
          leading: leading == null ? null : ExcludeSemantics(child: leading),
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
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 8,
          ),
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
        return tile;
      }

      if (label != null && onTap != null) {
        // Item acionável com rótulo próprio (com ou sem
        // headingLevel): UM nó nomeado (botão, e cabeçalho quando
        // headingLevel > 0) com o foco de teclado do ListTile
        // interno religado nele — ver _FocusLinkedControl. Antes o
        // Semantics rotulado excluía o tile e o Tab pousava no tile
        // sem o nó nomeado ganhar isFocused: silêncio no leitor.
        return _FocusLinkedControl(
          label: label,
          hint: hint,
          headingLevel: headingLevel > 0 ? headingLevel : null,
          enabled: enabled,
          liveRegion: false,
          selected: selected,
          onTap: enabled ? onTap : null,
          buildControl: buildTile,
        );
      }
      final tile = buildTile(null);
      if (label == null && hint == null) {
        // Item acionável com headingLevel: o Semantics de cabeçalho
        // funde no nó único do ListTile (título+subtítulo+trailing,
        // botão e cabeçalho num nó só, sem leitura duplicada).
        if (headingLevel == 0) return tile;
        return Semantics(header: true, headingLevel: headingLevel, child: tile);
      }
      return Semantics(
        label: label,
        hint: hint,
        header: headingLevel > 0 && label != null,
        headingLevel: headingLevel > 0 && label != null ? headingLevel : null,
        explicitChildNodes: label == null,
        child: label != null
            ? ExcludeSemantics(child: tile)
            : headingLevel > 0
            ? Semantics(header: true, headingLevel: headingLevel, child: tile)
            : tile,
      );
    },
    // Texto estático: legível pela semântica, nunca parada de Tab. Rótulo
    // alternativo (label) substitui o texto na leitura sem duplicar.
    'AccessibleText': (BuildContext context, DataSource source) {
      final text = source.v<String>(<Object>['text']) ?? '';
      final label = source.v<String>(<Object>['label']);
      final hint = source.v<String>(<Object>['hint']);
      final isLiveRegion = source.v<bool>(<Object>['liveRegion']) ?? false;

      // `style` é um mapa: ler campo a campo pelo caminho de chaves.
      // v<Map> dispara a asserção do RFW e derruba a tela.
      TextStyle? textStyle;
      if (source.isMap(<Object>['style'])) {
        textStyle = TextStyle(
          fontSize: _rfwNumber(source, <Object>['style', 'fontSize']),
          fontWeight: switch (source.v<String>(<Object>[
            'style',
            'fontWeight',
          ])) {
            'w100' => FontWeight.w100,
            'w200' => FontWeight.w200,
            'w300' => FontWeight.w300,
            'w400' || 'normal' => FontWeight.normal,
            'w500' => FontWeight.w500,
            'w600' => FontWeight.w600,
            'w700' || 'bold' => FontWeight.bold,
            'w800' => FontWeight.w800,
            'w900' => FontWeight.w900,
            _ => null,
          },
          color: _rfwStyleColor(source),
        );
      }

      final textWidget = Text(text, style: textStyle);
      if (label == null && hint == null && !isLiveRegion) return textWidget;
      return Semantics(
        label: label,
        hint: hint,
        liveRegion: isLiveRegion,
        child: label != null ? ExcludeSemantics(child: textWidget) : textWidget,
      );
    },
    // Ícone com significado: exige rótulo textual. Sem rótulo é decorativo e
    // sai da árvore de semântica (estado nunca só por ícone/cor).
    'AccessibleIcon': (BuildContext context, DataSource source) {
      final label = source.v<String>(<Object>['label']);
      final iconName = source.v<String>(<Object>['icon']) ?? '';
      final size = _rfwNumber(source, <Object>['size']) ?? 24;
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
      return _AccessibleTextField(
        label: source.v<String>(<Object>['label']) ?? '',
        hint: source.v<String>(<Object>['hint']),
        maxLines: source.v<int>(<Object>['maxLines']) ?? 1,
        initialValue: source.v<String>(<Object>['initialValue']) ?? '',
        obscureText: source.v<bool>(<Object>['obscureText']) ?? false,
        onChanged: source.handler(
          <Object>['onChanged'],
          (HandlerTrigger trigger) =>
              (String value) => trigger(<String, Object>{'value': value}),
        ),
        onSubmitted: source.handler(
          <Object>['onSubmitted'],
          (HandlerTrigger trigger) =>
              (String value) => trigger(<String, Object>{'value': value}),
        ),
        errorText: source.v<String>(<Object>['errorText']),
        helperText: source.v<String>(<Object>['helperText']),
        enabled: source.v<bool>(<Object>['enabled']) ?? true,
        required: source.v<bool>(<Object>['required']) ?? false,
        kind:
            (source.v<String>(<Object>['kind']) ??
                    source.v<String>(<Object>['autofill']) ??
                    '')
                .toLowerCase(),
        minLength: source.v<int>(<Object>['minLength']),
        submitOnEnter: source.v<bool>(<Object>['submitOnEnter']) ?? false,
        textInputActionName: source.v<String>(<Object>[
          'textInputAction',
        ])?.toLowerCase(),
        prefixIcon: source.optionalChild(<Object>['prefixIcon']),
        suffixIcon: source.optionalChild(<Object>['suffixIcon']),
      );
    },
    // Interruptor: UM nó semântico com título, subtítulo, estado
    // ligado/desligado e ação de toque. O SwitchListTile sozinho
    // deixava dois nós (o tile rotulado e o Switch sem nome, porque o
    // nó focável do Switch não funde no MergeSemantics dele), então a
    // semântica interna é excluída e o nó único fica aqui fora —
    // mesmo padrão do card clicável com rótulo. O foco de teclado e o
    // Enter/Espaço continuam no tile.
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

      // SwitchListTile não tem mais `focusColor` (removido no Flutter
      // atual): o foco de teclado aparece pelo overlayColor no estado
      // focused + contorno forte do VisibleFocusOutline.
      return Semantics(
        container: true,
        label: subtitle == null || subtitle.isEmpty
            ? title
            : '$title\n$subtitle',
        toggled: value,
        enabled: enabled,
        onTap: enabled && onChanged != null ? () => onChanged(!value) : null,
        child: ExcludeSemantics(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: VisibleFocusOutline(
              borderRadius: BorderRadius.circular(8),
              child: SwitchListTile(
                title: Text(title),
                subtitle: subtitle != null ? Text(subtitle) : null,
                value: value,
                onChanged: enabled ? onChanged : null,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                dense: false,
                overlayColor: WidgetStateProperty.resolveWith<Color?>((states) {
                  if (states.contains(WidgetState.focused)) {
                    return scheme.primary.withValues(alpha: 0.22);
                  }
                  if (states.contains(WidgetState.hovered)) {
                    return scheme.primary.withValues(alpha: 0.08);
                  }
                  return null;
                }),
                hoverColor: scheme.primary.withValues(alpha: 0.08),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ),
        ),
      );
    },
    // Botão: mantém o rótulo visível e anunciado durante o carregamento
    // (spinner + texto, nunca só spinner), com foco visível forte.
    // `headingLevel` opcional: o botão que é o título do card numa
    // lista longa (ex.: "Abrir <material>") vira também cabeçalho
    // navegável daquele nível — um nó só, cabeçalho+botão, título
    // anunciado uma vez (padrão <h3><button> da web). Sem rótulo
    // textual o nível é ignorado: cabeçalho sem nome não navega.
    'AccessibleButton': (BuildContext context, DataSource source) {
      final label = source.v<String>(<Object>['label']) ?? '';
      final hint = source.v<String>(<Object>['hint']);
      final onPressed = source.voidHandler(<Object>['onPressed']);
      final child = source.optionalChild(<Object>['child']);
      final enabled = source.v<bool>(<Object>['enabled']) ?? true;
      final variant = source.v<String>(<Object>['variant']) ?? 'elevated';
      final icon = source.optionalChild(<Object>['icon']);
      final isLoading = source.v<bool>(<Object>['isLoading']) ?? false;
      final headingLevel = (source.v<int>(<Object>['headingLevel']) ?? 0).clamp(
        0,
        6,
      );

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
          // Flexible: rótulo longo ("Abrir <título do material>") quebra
          // linha a 200% de fonte em tela estreita, sem overflow da Row.
          Flexible(child: child != null && label.isEmpty ? child : Text(label)),
        ],
      );

      final VoidCallback? action = enabled && !isLoading ? onPressed : null;
      Widget buildButton(FocusNode? focusNode) => switch (variant) {
        'outlined' => OutlinedButton(
          focusNode: focusNode,
          onPressed: action,
          style: accessibleButtonStyle(context),
          child: buttonChild,
        ),
        'text' => TextButton(
          focusNode: focusNode,
          onPressed: action,
          style: accessibleButtonStyle(
            context,
            minimumSize: const Size(64, 48),
          ),
          child: buttonChild,
        ),
        _ => ElevatedButton(
          focusNode: focusNode,
          onPressed: action,
          style: accessibleButtonStyle(context),
          child: buttonChild,
        ),
      };

      if (headingLevel > 0 && label.isNotEmpty) {
        // UM nó semântico nomeado (cabeçalho+botão) com o foco de
        // teclado do botão interno religado nele: ver
        // _FocusLinkedControl. Sem religar, o Tab pousava no botão
        // excluído da semântica e o leitor ficava silencioso.
        return _FocusLinkedControl(
          label: label,
          hint: isLoading ? 'Carregando, aguarde' : hint,
          headingLevel: headingLevel,
          enabled: action != null,
          liveRegion: isLoading,
          selected: null,
          onTap: action,
          buildControl: buildButton,
        );
      }
      final Widget button = buildButton(null);
      // O botão já anuncia o próprio rótulo; só acrescentamos dica/estado de
      // carregamento quando existem, sem duplicar o nome.
      if (hint == null && !isLoading) return button;
      return Semantics(
        hint: isLoading ? 'Carregando, aguarde' : hint,
        liveRegion: isLoading,
        child: button,
      );
    },
    // Slider com rótulo e valor visível que atualiza ao arrastar, além do
    // valor anunciado em texto (não só posição/cor).
    'AccessibleSlider': (BuildContext context, DataSource source) {
      return _AccessibleSlider(
        label: source.v<String>(<Object>['label']) ?? '',
        // Valor vindo de data.* pode ser int no JSON: aceitar os dois.
        value: _rfwNumber(source, <Object>['value']) ?? 0,
        min: _rfwNumber(source, <Object>['min']) ?? 0,
        max: _rfwNumber(source, <Object>['max']) ?? 1,
        divisions: source.v<int>(<Object>['divisions']),
        unit: source.v<String>(<Object>['unit']) ?? '',
        enabled: source.v<bool>(<Object>['enabled']) ?? true,
        onChanged: source.handler(
          <Object>['onChanged'],
          (HandlerTrigger trigger) =>
              (double next) => trigger(<String, Object>{'value': next}),
        ),
      );
    },
  });
}

/// Campo de texto acessível com estado próprio: controlador, nó de foco e
/// registro no [AcessiliaFormScope] para validação com erro associado ao
/// campo e foco movido ao primeiro campo inválido no submit.
///
/// `kind`/`autofill` aceitos: email, password, name, username, phone,
/// number, multiline/text. Sem `kind`, infere de obscureText/label.
/// Enter em campo de senha (ou `submitOnEnter: true`) envia o formulário:
/// usa o `onSubmitted` da tela quando ele existe; senão pede o submit à
/// página pelo escopo (ex.: login).
class _AccessibleTextField extends StatefulWidget {
  const _AccessibleTextField({
    required this.label,
    required this.hint,
    required this.maxLines,
    required this.initialValue,
    required this.obscureText,
    required this.onChanged,
    required this.onSubmitted,
    required this.errorText,
    required this.helperText,
    required this.enabled,
    required this.required,
    required this.kind,
    required this.minLength,
    required this.submitOnEnter,
    required this.textInputActionName,
    required this.prefixIcon,
    required this.suffixIcon,
  });

  final String label;
  final String? hint;
  final int maxLines;
  final String initialValue;
  final bool obscureText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final String? errorText;
  final String? helperText;
  final bool enabled;
  final bool required;
  final String kind;
  final int? minLength;
  final bool submitOnEnter;
  final String? textInputActionName;
  final Widget? prefixIcon;
  final Widget? suffixIcon;

  @override
  State<_AccessibleTextField> createState() => _AccessibleTextFieldState();
}

class _AccessibleTextFieldState extends State<_AccessibleTextField> {
  late final TextEditingController _controller;

  /// O erro de validação já foi mostrado à pessoa (interagiu com o
  /// campo ou tentou enviar). Antes disso, campo obrigatório vazio
  /// NÃO é anunciado como inválido: aria-invalid só com erro visível.
  bool _errorVisible = false;

  /// Senha visível a pedido da pessoa ("Mostrar senha", como na web).
  /// Começa oculta; alternar não muda o valor nem tira o foco do campo.
  bool _passwordVisible = false;
  final FocusNode _focusNode = FocusNode();
  AcessiliaFormRegistry? _registry;
  late final AcessiliaFormFieldRegistration _registration;

  bool get _isEmail {
    final lowerLabel = widget.label.toLowerCase();
    return widget.kind == 'email' ||
        lowerLabel.contains('e-mail') ||
        lowerLabel.contains('email');
  }

  bool get _isPassword {
    final lowerLabel = widget.label.toLowerCase();
    return widget.obscureText ||
        widget.kind == 'password' ||
        lowerLabel.contains('senha');
  }

  bool get _isName =>
      widget.kind == 'name' || widget.label.toLowerCase().contains('nome');

  bool get _isPhone =>
      widget.kind == 'phone' || widget.label.toLowerCase().contains('telefone');

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
    _registration = AcessiliaFormFieldRegistration(
      label: widget.label,
      focusNode: _focusNode,
      validate: () => _validate(_controller.text),
      isPassword: _isPassword,
      isEmail: _isEmail,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final registry = AcessiliaFormScope.maybeOf(context)?.registry;
    if (registry != _registry) {
      _registry?.unregister(_registration);
      _registry = registry;
      _registry?.register(_registration);
    }
  }

  @override
  void didUpdateWidget(_AccessibleTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    _registration.label = widget.label;
    _registration.isPassword = _isPassword;
    _registration.isEmail = _isEmail;
    // Valor inicial que chega depois (formulário de edição pré-preenchido)
    // entra no campo, sem atropelar o que a pessoa está digitando focada.
    if (widget.initialValue != oldWidget.initialValue &&
        widget.initialValue != _controller.text &&
        !_focusNode.hasFocus) {
      _controller.text = widget.initialValue;
    }
  }

  @override
  void dispose() {
    _registry?.unregister(_registration);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  String? _validate(String? value) {
    final text = (value ?? '').trim();
    final String? error;
    if (widget.required && text.isEmpty) {
      error = 'Preencha o campo ${widget.label}.';
    } else if (_isEmail && text.isNotEmpty && !_looksLikeEmail(text)) {
      error = 'Informe um e-mail válido, por exemplo nome@instituicao.br.';
    } else if (widget.minLength != null &&
        text.isNotEmpty &&
        text.length < widget.minLength!) {
      error =
          'O campo ${widget.label} precisa de pelo menos '
          '${widget.minLength} caracteres.';
    } else {
      error = null;
    }
    return error;
  }

  /// Validador do [TextFormField]: quando o formulário valida (submit
  /// ou autovalidação após interagir), o erro passa a ser o erro
  /// exibido — e o `validationResult` semântico acompanha. O
  /// setState vai para depois do frame porque o validador pode rodar
  /// durante a construção/validação do formulário.
  String? _formValidator(String? value) {
    final error = _validate(value);
    if (error != null && !_errorVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_errorVisible) {
          setState(() => _errorVisible = true);
        }
      });
    }
    return error;
  }

  void _handleChanged(String value) {
    // Interagiu: a autovalidação passa a mostrar o erro junto do
    // campo, então o estado inválido semântico vale a partir daqui.
    if (!_errorVisible) {
      setState(() => _errorVisible = true);
    }
    widget.onChanged?.call(value);
  }

  TextInputAction get _textInputAction {
    switch (widget.textInputActionName) {
      case 'done':
        return TextInputAction.done;
      case 'go':
        return TextInputAction.go;
      case 'send':
        return TextInputAction.send;
      case 'search':
        return TextInputAction.search;
      case 'next':
        return TextInputAction.next;
      case 'newline':
        return TextInputAction.newline;
    }
    if (widget.maxLines > 1 && !_isPassword) {
      return TextInputAction.newline;
    }
    // Senha é o último campo do login: Enter envia, não pula de campo.
    if (_isPassword || widget.submitOnEnter) return TextInputAction.done;
    return TextInputAction.next;
  }

  void _handleSubmitted(String value) {
    final onSubmitted = widget.onSubmitted;
    if (onSubmitted != null) {
      onSubmitted(value);
      return;
    }
    if (_isPassword || widget.submitOnEnter) {
      AcessiliaFormScope.maybeOf(context)?.onSubmitRequested?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final TextInputType keyboardType;
    final List<String>? autofillHints;
    if (_isEmail) {
      keyboardType = TextInputType.emailAddress;
      autofillHints = const <String>[AutofillHints.email];
    } else if (_isPassword) {
      keyboardType = TextInputType.visiblePassword;
      autofillHints = const <String>[AutofillHints.password];
    } else if (_isName) {
      keyboardType = TextInputType.name;
      autofillHints = const <String>[AutofillHints.name];
    } else if (_isPhone) {
      keyboardType = TextInputType.phone;
      autofillHints = const <String>[AutofillHints.telephoneNumber];
    } else if (widget.kind == 'number') {
      keyboardType = TextInputType.number;
      autofillHints = null;
    } else if (widget.maxLines > 1) {
      keyboardType = TextInputType.multiline;
      autofillHints = null;
    } else {
      keyboardType = TextInputType.text;
      autofillHints = null;
    }

    final scheme = Theme.of(context).colorScheme;
    // Erro exibido agora: o que a tela mandou (errorText) ou a
    // validação local depois que a pessoa interagiu/tentou enviar.
    // Mesma prioridade do visual: o erro da validação local (quando
    // já visível) sobrescreve o que a tela mandou, como o
    // TextFormField faz com o decoration.error.
    final displayedError =
        (_errorVisible ? _validate(_controller.text) : null) ??
        widget.errorText;
    final hasError = displayedError != null && displayedError.isNotEmpty;
    // Obrigatório e inválido também como estado programático
    // (aria-required / aria-invalid), não só no texto do rótulo e do
    // erro: é o que o leitor de tela anuncia ao focar o campo. As
    // propriedades fundem no nó do próprio campo (sem container),
    // junto de rótulo e isTextField.
    // Erro visual fora da semântica: com `errorText` o InputDecorator
    // anuncia o erro DUAS vezes (hint do campo + nó liveRegion do
    // texto abaixo). Aqui o texto visível é excluído e o erro entra
    // uma vez só, como hint do próprio campo (abaixo), associado a
    // ele como o aria-describedby da web. Ao enviar, o foco vai para
    // o primeiro campo inválido e o leitor anuncia rótulo + erro.
    Widget? errorWidget;
    if (widget.errorText != null && widget.errorText!.isNotEmpty) {
      errorWidget = ExcludeSemantics(
        child: Text(
          widget.errorText!,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: scheme.error),
        ),
      );
    }
    return Semantics(
      // API atual: isRequired é bool? (não ui.Tristate); validationResult
      // continua sendo o enum ui.SemanticsValidationResult.
      isRequired: widget.required,
      hint: hasError ? displayedError : null,
      validationResult: hasError
          ? ui.SemanticsValidationResult.invalid
          : ui.SemanticsValidationResult.none,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: TextFormField(
          controller: _controller,
          focusNode: _focusNode,
          obscureText: _isPassword && !_passwordVisible,
          maxLines: _isPassword ? 1 : widget.maxLines,
          enabled: widget.enabled,
          keyboardType: keyboardType,
          autofillHints: autofillHints,
          textInputAction: _textInputAction,
          autocorrect: !_isEmail && !_isPassword,
          enableSuggestions: !_isPassword,
          // Depois da primeira interação, o erro aparece/some conforme a
          // pessoa corrige; no submit a página valida tudo de uma vez.
          autovalidateMode: AutovalidateMode.onUserInteraction,
          decoration: InputDecoration(
            // Rótulo visível e persistente; obrigatório indicado em texto,
            // não só por cor/asterisco solto.
            labelText: widget.required
                ? '${widget.label} (obrigatório)'
                : widget.label,
            hintText: widget.hint,
            helperText: widget.helperText,
            helperMaxLines: 3,
            // Sem errorText (ver errorWidget acima): o erro do
            // servidor e o da validação local entram pelo mesmo
            // caminho visual excluído da semântica.
            error: errorWidget,
            border: const OutlineInputBorder(),
            // Foco de teclado inconfundível também no campo.
            focusedBorder: OutlineInputBorder(
              borderSide: BorderSide(color: scheme.primary, width: 3),
            ),
            prefixIcon: widget.prefixIcon,
            // Campo de senha ganha "Mostrar/Ocultar senha" do cliente
            // (consistente com o checkbox da web), mesmo que a tela
            // remota não mande sufixo. Rótulo textual via tooltip,
            // estado anunciado pela troca do rótulo, alvo de 48px e
            // foco visível pelo tema de IconButton. Se a tela mandar
            // um sufixo próprio, ele continua ao lado do alternador.
            suffixIcon: _isPassword
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (widget.suffixIcon != null) widget.suffixIcon!,
                      IconButton(
                        tooltip: _passwordVisible
                            ? 'Ocultar senha'
                            : 'Mostrar senha',
                        icon: ExcludeSemantics(
                          child: Icon(
                            _passwordVisible
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                          ),
                        ),
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: widget.enabled
                            ? () => setState(
                                () => _passwordVisible = !_passwordVisible,
                              )
                            : null,
                      ),
                    ],
                  )
                : widget.suffixIcon,
            filled: true,
            fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
          ),
          onChanged: _handleChanged,
          onFieldSubmitted: _handleSubmitted,
          validator: _formValidator,
          errorBuilder: (BuildContext context, String errorText) =>
              ExcludeSemantics(
                child: Text(
                  errorText,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: Theme.of(context).colorScheme.error),
                ),
              ),
        ),
      ),
    );
  }
}

/// Slider com valor em estado local: o rótulo visível, o balão de valor e o
/// valor anunciado atualizam na hora ao arrastar/teclar, sem esperar a tela
/// remota reconstruir com o novo valor.
class _AccessibleSlider extends StatefulWidget {
  const _AccessibleSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.unit,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String unit;
  final bool enabled;
  final ValueChanged<double>? onChanged;

  @override
  State<_AccessibleSlider> createState() => _AccessibleSliderState();
}

class _AccessibleSliderState extends State<_AccessibleSlider> {
  late double _value;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _value = widget.value.clamp(widget.min, widget.max);
  }

  @override
  void didUpdateWidget(_AccessibleSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Valor vindo da tela (ex.: preferência carregada) sincroniza, mas não
    // atropela o arrasto em andamento.
    if (!_dragging && widget.value != oldWidget.value) {
      _value = widget.value.clamp(widget.min, widget.max);
    }
  }

  String _valueText(double value) => '${value.round()}${widget.unit}';

  @override
  Widget build(BuildContext context) {
    final valueText = _valueText(_value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (widget.label.isNotEmpty)
          // Rótulo visível com o valor atual. Fora da semântica: o próprio
          // slider já anuncia nome + valor, sem leitura duplicada.
          ExcludeSemantics(
            child: Text(
              '${widget.label}: $valueText',
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        // Nome acessível pelo próprio Slider: o `label` dele é o
        // rótulo semântico do nó do slider (e o texto do balão ao
        // arrastar). Envolver em Semantics(label:) criava um nó de
        // texto solto ao lado de um slider sem nome, e
        // MergeSemantics duplicava o valor. "Nome: valor" no label +
        // valor formatado no semanticFormatterCallback anunciam
        // nome, papel de slider e valor num nó só.
        VisibleFocusOutline(
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Slider(
              value: _value,
              min: widget.min,
              max: widget.max,
              divisions: widget.divisions,
              label: widget.label.isEmpty
                  ? valueText
                  : '${widget.label}: $valueText',
              semanticFormatterCallback: _valueText,
              onChangeStart: (_) => _dragging = true,
              onChangeEnd: (_) => _dragging = false,
              onChanged: widget.enabled && widget.onChanged != null
                  ? (next) {
                      setState(() => _value = next);
                      widget.onChanged!(next);
                    }
                  : null,
            ),
          ),
        ),
      ],
    );
  }
}

bool _looksLikeEmail(String text) {
  final at = text.indexOf('@');
  return at > 0 &&
      at < text.length - 1 &&
      text.indexOf('.', at) > at + 1 &&
      !text.contains(' ');
}
