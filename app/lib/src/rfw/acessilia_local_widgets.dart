import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:rfw/rfw.dart';

import 'field_validation.dart';
part 'acessilia_form_registry.dart';
part 'acessilia_widget_libraries.dart';
part 'acessilia_long_text_blocks.dart';
part 'acessilia_long_text_classify.dart';
part 'acessilia_long_text_plain.dart';
part 'acessilia_accessibility_widgets.dart';
part 'acessilia_form_widgets_library.dart';
part 'acessilia_text_field.dart';
part 'acessilia_select_fields.dart';
part 'acessilia_slider_validators.dart';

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

  /// Botão em andamento (aria-disabled focável): aparência
  /// atenuada de desabilitado, mas o controle continua focável e
  /// o rótulo legível — quem anuncia o estado é a semântica.
  bool muted = false,
}) {
  final scheme = Theme.of(context).colorScheme;
  return ButtonStyle(
    minimumSize: WidgetStatePropertyAll<Size>(minimumSize),
    backgroundColor: muted
        ? WidgetStatePropertyAll<Color>(
            scheme.onSurface.withValues(alpha: 0.12),
          )
        : null,
    foregroundColor: muted
        ? WidgetStatePropertyAll<Color>(
            scheme.onSurface.withValues(alpha: 0.62),
          )
        : null,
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

/// Botão só de ícone com nome acessível de verdade.
///
/// `IconButton(tooltip: ...)` sozinho NÃO basta: o tooltip vira o
/// campo `tooltip` da semântica, e no Linux/AT-SPI isso não vira o
/// nome do nó — o Orca anuncia só "botão" (verificado na Etapa 7,
/// com Orca 46 + árvore AT-SPI do app real: atalhos, recarregar,
/// sair e mostrar senha apareciam como `push button ''`). O nome
/// precisa ir no `label`, que é o que toda plataforma expõe; o
/// tooltip fica para quem enxerga e passa o mouse.
class NamedIconButton extends StatelessWidget {
  const NamedIconButton({
    super.key,
    required this.name,
    required this.icon,
    required this.onPressed,
    this.focusNode,
    this.iconSize,
    this.constraints,
  });

  /// Nome acessível E tooltip (o mesmo texto nos dois).
  final String name;
  final Widget icon;
  final VoidCallback? onPressed;
  final FocusNode? focusNode;
  final double? iconSize;
  final BoxConstraints? constraints;

  @override
  Widget build(BuildContext context) {
    // AcessiliaFocusLinkedControl (padrão da etapa F): UM nó com
    // label + papel de botão + ação + foco religado, controle
    // interno fora da semântica. Semantics(label) em volta do
    // IconButton não funde (nó focável dele não merge): sobravam
    // dois nós, um nomeado sem ação e o botão sem nome.
    return AcessiliaFocusLinkedControl(
      label: name,
      hint: null,
      headingLevel: null,
      enabled: onPressed != null,
      liveRegion: false,
      selected: null,
      onTap: onPressed,
      focusNode: focusNode,
      buildControl: (FocusNode fn) => IconButton(
        focusNode: fn,
        tooltip: name,
        icon: ExcludeSemantics(child: icon),
        iconSize: iconSize,
        constraints: constraints,
        onPressed: onPressed,
      ),
    );
  }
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
/// lista rotulado, card clicável rotulado, interruptor e caixa de
/// seleção): UM nó semântico com nome, papel (botão por padrão;
/// interruptor com `toggled`, caixa com `checked`, ambos sem papel
/// de botão), ação de toque e, quando pedido, cabeçalho
/// (`headingLevel`), com o controle interno fora da semântica para
/// o título não ser anunciado duas vezes. Excluir o controle
/// interno, porém, desliga o foco semântico dele: sem religar, o
/// Tab pousava no controle e o leitor de tela ficava silencioso (o
/// nó nomeado nunca ganhava `isFocused`) — foi o caso do switch e
/// do card rotulado, corrigido na etapa F. Aqui o nó de foco de
/// teclado é do wrapper e alimenta o `focused`/`focusable` do nó
/// nomeado; no sentido inverso, a ação semântica de foco
/// (`onFocus`, leitor de tela pousando no nó) pede o foco de
/// teclado ao controle, para Enter/Espaço agirem no mesmo elemento
/// que o leitor anunciou.
/// Controle nomeado com foco religado (ver comentário da classe):
/// público para os botões nativos do cliente (arquivo/enviar do
/// upload) e para o switchTile do diálogo de preferências
/// anunciarem nome, estado e erro num nó só, sem o Tab pousar em
/// silêncio no controle excluído da semântica.
class AcessiliaFocusLinkedControl extends StatefulWidget {
  const AcessiliaFocusLinkedControl({
    super.key,
    required this.label,
    required this.hint,
    required this.headingLevel,
    required this.enabled,
    required this.liveRegion,
    required this.selected,
    required this.onTap,
    required this.buildControl,
    this.isButton = true,
    this.toggled,
    this.checked,
    this.isRequired,
    this.validationResult,
    this.focusNode,
    this.focusableWhenDisabled = false,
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

  /// Papel de botão (padrão: botão, item de lista e card
  /// acionáveis). Interruptor/caixa passam false: o papel deles
  /// vem de [toggled]/[checked], e anunciar "botão, interruptor"
  /// confundiria o estado.
  final bool isButton;

  /// Estado ligado/desligado (interruptor), ou null se não se aplica.
  final bool? toggled;

  /// Estado marcado/desmarcado (caixa de seleção), ou null.
  final bool? checked;

  /// Obrigatório/inválido programáticos no mesmo nó nomeado
  /// (botão de selecionar arquivo do upload).
  final bool? isRequired;
  final ui.SemanticsValidationResult? validationResult;

  /// Nó de foco externo opcional (a página foca o botão ao
  /// apontar o erro); sem ele, o controle cria o próprio.
  final FocusNode? focusNode;

  /// Padrão aria-disabled: desabilitado TEMPORÁRIO (carregando)
  /// continua focável — Tab e leitor de tela pousam nele e ouvem
  /// o estado, e o foco de quem apertou o botão NÃO some durante
  /// o andamento nem precisa ser restaurado depois. O controle
  /// interno precisa continuar focável (onPressed de guarda que
  /// anuncia, nunca null) para o foco de teclado acompanhar.
  final bool focusableWhenDisabled;

  @override
  State<AcessiliaFocusLinkedControl> createState() =>
      _FocusLinkedControlState();
}

class _FocusLinkedControlState extends State<AcessiliaFocusLinkedControl> {
  late final FocusNode _focusNode = widget.focusNode ?? FocusNode();
  bool get _ownsFocusNode => widget.focusNode == null;
  // Nó externo pode já chegar focado (autofocus/restauração).
  late bool _focused = _focusNode.hasFocus;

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
    if (_ownsFocusNode) _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      header: widget.headingLevel != null,
      headingLevel: widget.headingLevel,
      button: widget.isButton,
      toggled: widget.toggled,
      checked: widget.checked,
      label: widget.label,
      hint: widget.hint,
      isRequired: widget.isRequired,
      validationResult:
          widget.validationResult ?? ui.SemanticsValidationResult.none,
      liveRegion: widget.liveRegion,
      enabled: widget.enabled,
      selected: widget.selected,
      // Desabilitado permanente não é parada de Tab nem de leitor.
      // Desabilitado temporário (carregando, aria-disabled) É:
      // focusable/focused acompanham o foco de teclado para o
      // leitor anunciar nome + estado onde a pessoa já estava.
      focusable: widget.enabled || widget.focusableWhenDisabled,
      focused: widget.enabled || widget.focusableWhenDisabled ? _focused : null,
      onTap: widget.onTap,
      onFocus: widget.enabled || widget.focusableWhenDisabled
          ? _focusNode.requestFocus
          : null,
      child: ExcludeSemantics(child: widget.buildControl(_focusNode)),
    );
  }
}

/// Ações em andamento na página, por chave (`busyKey` do botão e
/// do evento dele — endpoint/URL que identifica AQUELE botão).
///
/// O estado de andamento da tela (`data.isSubmitting` etc.) é por
/// TIPO de ação: sem a chave, apertar "Baixar" num item marcava
/// TODOS os botões de download da lista como carregando. Com a
/// chave, só o botão apertado anuncia carregando; os outros do
/// mesmo tipo ficam desabilitados focáveis aguardando.
class AcessiliaBusyScope extends InheritedWidget {
  const AcessiliaBusyScope({
    super.key,
    required this.busyKeys,
    required super.child,
  });

  final Set<String> busyKeys;

  static AcessiliaBusyScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<AcessiliaBusyScope>();
  }

  @override
  bool updateShouldNotify(AcessiliaBusyScope oldWidget) {
    return busyKeys.length != oldWidget.busyKeys.length ||
        !busyKeys.containsAll(oldWidget.busyKeys);
  }
}

/// Anuncia ao leitor de tela a partir de um widget local (guarda
/// de botão em andamento apertado de novo: nunca silêncio).
void announceToScreenReader(BuildContext context, String message) {
  if (!MediaQuery.supportsAnnounceOf(context)) return;
  SemanticsService.sendAnnouncement(
    View.of(context),
    message,
    Directionality.of(context),
  );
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
