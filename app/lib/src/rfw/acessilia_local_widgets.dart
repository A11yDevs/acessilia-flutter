import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsService;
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

  /// Mostra o erro atual junto do campo (hint + inválido +
  /// texto visível). A página chama no submit para TODOS os
  /// campos inválidos — inclusive os que não são FormField
  /// (grupo de caixas), cujo erro não aparecia no envio.
  void Function()? showError;

  /// Erro de conjunto apontado pela página neste campo (ex.:
  /// término anterior ao início mora no campo de término, com
  /// hint + inválido, não só numa mensagem solta). Null limpa.
  void Function(String? error)? setExternalError;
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
    final field = fieldContaining(needle);
    if (field == null) return false;
    field.focusNode.requestFocus();
    return true;
  }

  /// Primeiro campo cujo rótulo contém [needle], ou null.
  AcessiliaFormFieldRegistration? fieldContaining(String needle) {
    final target = needle.toLowerCase();
    for (final field in _fields) {
      if (field.label.toLowerCase().contains(target)) return field;
    }
    return null;
  }

  /// Limpa erros de conjunto de todos os campos (a pessoa mexeu
  /// numa das datas: o erro antigo não vale mais até revalidar).
  void clearExternalErrors() {
    for (final field in _fields) {
      field.setExternalError?.call(null);
    }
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
        // O argumento RFW continua se chamando cacheExtent (pixels);
        // a propriedade do ListView virou scrollCacheExtent.
        scrollCacheExtent: switch (_rfwNumber(source, <Object>[
          'cacheExtent',
        ])) {
          null => null,
          final pixels => ScrollCacheExtent.pixels(pixels),
        },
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

/// Estilo visual de cabeçalho por nível (1–6), compartilhado por
/// `SemanticHeader` e pelos cabeçalhos do `AccessibleLongText`: o
/// nível real vai na semântica, o tamanho só acompanha.
TextStyle? _headingStyle(BuildContext context, int level) {
  final textTheme = Theme.of(context).textTheme;
  return switch (level.clamp(1, 6)) {
    1 => textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.bold),
    2 => textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold),
    3 => textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
    4 => textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
    5 => textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    _ => textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
  };
}

/// Um bloco do `AccessibleLongText` (parágrafo, cabeçalho, item…).
/// `listIndex` é anulável: item ordenado sem índice conhecido NÃO
/// ganha um "0." inventado — renderiza sem número.
typedef _LongTextBlock = ({
  String kind,
  String text,
  int level,
  bool ordered,
  int? listIndex,
  int listDepth,
});

_LongTextBlock _longTextBlock(
  String kind,
  String text, {
  int level = 3,
  bool ordered = false,
  int? listIndex,
  int listDepth = 0,
}) => (
  kind: kind,
  text: text,
  level: level,
  ordered: ordered,
  listIndex: listIndex,
  listDepth: listDepth,
);

String _normalizedTitleCompare(String value) => value
    .toLowerCase()
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(RegExp(r'^[\s"“”«»]+|[\s"“”«».:;!?…]+$'), '')
    .trim();

/// Lê `blocks` do RFW: lista de mapas {kind, text, level, ordered,
/// listIndex, listDepth} composta pelo servidor a partir do HTML
/// processado. Campo a campo pelo caminho de chaves, como `options`
/// dos seletores — nunca `v<List>`/`v<Map>`.
///
/// O nível do cabeçalho é preso em 3–6: o título do material já é
/// o H2 da tela, então bloco nenhum pode virar H1/H2 concorrente
/// (nem nível inválido > 6 vindo de cache/servidor antigo).
/// `listIndex` ausente ou ≤ 0 vira `null` (sem número), nunca 0.
List<_LongTextBlock> _longTextBlocksFromSource(DataSource source) {
  final blocks = <_LongTextBlock>[];
  if (!source.isList(<Object>['blocks'])) return blocks;
  for (var i = 0; i < source.length(<Object>['blocks']); i++) {
    if (!source.isMap(<Object>['blocks', i])) continue;
    final text = (source.v<String>(<Object>['blocks', i, 'text']) ?? '').trim();
    if (text.isEmpty) continue;
    final rawIndex = source.v<int>(<Object>['blocks', i, 'listIndex']);
    blocks.add(
      _longTextBlock(
        source.v<String>(<Object>['blocks', i, 'kind']) ?? 'paragraph',
        text,
        level: (source.v<int>(<Object>['blocks', i, 'level']) ?? 3).clamp(3, 6),
        ordered: source.v<bool>(<Object>['blocks', i, 'ordered']) ?? false,
        listIndex: rawIndex != null && rawIndex > 0 ? rawIndex : null,
        listDepth: (source.v<int>(<Object>['blocks', i, 'listDepth']) ?? 0)
            .clamp(0, 6),
      ),
    );
  }
  return blocks;
}

/// Maior texto que um nó de leitura deve carregar; espelha
/// `maxScreenBlockChars` do servidor.
const int _maxLongTextBlockChars = 600;

/// Quebra uma frase única maior que o limite em fronteira de
/// oração (`,`, `;`, `:`), depois de palavra, depois corte seco
/// (token gigante). Espelha `_splitOversizedSentence` do servidor.
List<String> _splitOversizedSentence(String sentence) {
  final pieces = <String>[];
  var rest = sentence.trim();
  while (rest.length > _maxLongTextBlockChars) {
    final window = rest.substring(0, _maxLongTextBlockChars);
    var cut = -1;
    for (var i = window.length - 1; i >= _maxLongTextBlockChars ~/ 2; i--) {
      if (',;:'.contains(window[i]) &&
          i + 1 < rest.length &&
          rest[i + 1] == ' ') {
        cut = i + 1;
        break;
      }
    }
    if (cut < 0) cut = window.lastIndexOf(' ');
    if (cut <= 0) {
      pieces.add(window);
      rest = rest.substring(_maxLongTextBlockChars).trimLeft();
    } else {
      pieces.add(rest.substring(0, cut).trim());
      rest = rest.substring(cut).trimLeft();
    }
  }
  if (rest.isNotEmpty) pieces.add(rest);
  return pieces;
}

/// Quebra um parágrafo longo em nós de até
/// [_maxLongTextBlockChars]: fronteiras de frase primeiro
/// (pontuação + espaço + maiúscula/dígito/aspas — "3.14" nunca
/// quebra) e, para uma frase única maior que o limite, fronteiras
/// de oração/palavra. Juntar os pedaços com espaço reproduz o texto.
List<String> _splitLongParagraph(String text) {
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.length <= _maxLongTextBlockChars) return [clean];
  final sentences = <String>[];
  var start = 0;
  for (var i = 0; i < clean.length; i++) {
    if (!'.!?…'.contains(clean[i])) continue;
    var end = i + 1;
    while (end < clean.length && '"”»)]'.contains(clean[end])) {
      end++;
    }
    if (end >= clean.length || clean[end] != ' ') continue;
    final next = end + 1 < clean.length ? clean[end + 1] : '';
    if (!RegExp(r'[A-ZÀ-ÖØ-Þ0-9"“«(]').hasMatch(next)) continue;
    sentences.add(clean.substring(start, end).trim());
    start = end + 1;
    i = end;
  }
  final rest = clean.substring(start).trim();
  if (rest.isNotEmpty) sentences.add(rest);

  final units = <String>[
    for (final sentence in sentences) ..._splitOversizedSentence(sentence),
  ];
  final chunks = <String>[];
  var current = '';
  for (final unit in units) {
    if (current.isEmpty) {
      current = unit;
    } else if (current.length + 1 + unit.length <= _maxLongTextBlockChars) {
      current = '$current $unit';
    } else {
      chunks.add(current);
      current = unit;
    }
  }
  if (current.isNotEmpty) chunks.add(current);
  return chunks;
}

/// Quebra texto pré-formatado em nós de até
/// [_maxLongTextBlockChars] MANTENDO as quebras de linha: linhas
/// inteiras são agrupadas e uma linha maior que o limite quebra em
/// fronteira de palavra. Espelha `splitPreformatted` do servidor.
List<String> _splitPreformatted(String text) {
  final lines = text
      .replaceAll('\r\n', '\n')
      .split('\n')
      .map((line) => line.trimRight())
      .toList();
  while (lines.isNotEmpty && lines.first.trim().isEmpty) {
    lines.removeAt(0);
  }
  while (lines.isNotEmpty && lines.last.trim().isEmpty) {
    lines.removeLast();
  }
  if (lines.isEmpty) return const [];
  final units = <String>[
    for (final line in lines)
      if (line.length <= _maxLongTextBlockChars)
        line
      else
        ..._splitOversizedSentence(line.trim()),
  ];
  final chunks = <String>[];
  var current = '';
  for (final unit in units) {
    if (current.isEmpty) {
      current = unit;
    } else if (current.length + 1 + unit.length <= _maxLongTextBlockChars) {
      current = '$current\n$unit';
    } else {
      chunks.add(current);
      current = unit;
    }
  }
  if (current.isNotEmpty) chunks.add(current);
  return chunks;
}

/// Reparte qualquer bloco longo vindo do servidor (cache antigo
/// pode trazer item de lista, `<pre>`, heading ou frase gigantes):
/// nenhum nó passa de [_maxLongTextBlockChars]. Num item de lista
/// o marcador/índice fica só no primeiro pedaço — repetir "2." em
/// cada continuação anunciaria vários itens — e o resto vira
/// parágrafo de continuação. Idem para a citação ("Citação:" uma
/// vez só) e para o heading longo (anúncio uma vez só).
List<_LongTextBlock> _expandLongTextBlocks(List<_LongTextBlock> blocks) {
  final out = <_LongTextBlock>[];
  for (final block in blocks) {
    switch (block.kind) {
      case 'preformatted':
        for (final chunk in _splitPreformatted(block.text)) {
          out.add(_longTextBlock('preformatted', chunk));
        }
      case 'listItem':
        final chunks = _splitLongParagraph(block.text);
        for (var i = 0; i < chunks.length; i++) {
          out.add(
            i == 0
                ? _longTextBlock(
                    'listItem',
                    chunks[i],
                    ordered: block.ordered,
                    listIndex: block.listIndex,
                    listDepth: block.listDepth,
                  )
                : _longTextBlock('paragraph', chunks[i]),
          );
        }
      case 'blockquote':
        final chunks = _splitLongParagraph(block.text);
        for (var i = 0; i < chunks.length; i++) {
          out.add(
            _longTextBlock(i == 0 ? 'blockquote' : 'paragraph', chunks[i]),
          );
        }
      case 'heading':
        // Heading longo reparte como parágrafo: papel/nível só no
        // primeiro pedaço (repetir o anúncio de cabeçalho em cada
        // continuação poluiria a navegação por cabeçalhos), o
        // resto é parágrafo de continuação. Nenhum nó passa do
        // limite, cabeçalho ou não.
        final chunks = _splitLongParagraph(block.text);
        for (var i = 0; i < chunks.length; i++) {
          out.add(
            i == 0
                ? _longTextBlock('heading', chunks[i], level: block.level)
                : _longTextBlock('paragraph', chunks[i]),
          );
        }
      default:
        for (final chunk in _splitLongParagraph(block.text)) {
          out.add(_longTextBlock('paragraph', chunk));
        }
    }
  }
  return out;
}

/// Finite verbs / sentence markers that turn a heading-shaped line
/// into a sentence ("1.2 Apresenta os resultados…", "Capítulo 1:
/// neste capítulo apresentamos…", "A FUNÇÃO CRESCE SEM PARAR").
/// A real title is a noun phrase; when one of these shows up the
/// line stays a paragraph — a missed heading is far cheaper than
/// a false one polluting navigation.
final Set<String> _sentenceMarkers =
    ('é são foi foram está estão estava estavam era eram será serão '
            'há havia tem têm teve tiveram fica ficam ficou '
            'apresenta apresentam apresentamos apresentou apresentaram '
            'mostra mostram mostrou descreve descrevem descreveu aborda '
            'abordam tratam discute discutem define definem definiu calcula '
            'calculam calculou representa representam representou corresponde '
            'correspondem indica indicam indicou possui possuem deve devem '
            'deveria pode podem podia fica ficam começa começam começou '
            'termina terminam terminou contém contêm inclui incluem permite '
            'permitem resulta resultam ocorre ocorrem ocorreu acontece '
            'acontecem significa significam existe existem existiu segue '
            'seguem seguiu traz trazem trouxe faz fazem fez diz dizem disse '
            'vai vão foi vem vêm veio quer querem quis neste nesta nesse '
            'nessa você vocês nós eles elas eu saiu viu leu '
            'deu pôs soube pôde esteve cresce crescem cresceu diminui '
            'diminuem aumentou aumenta aumentam funciona funcionam funcionou '
            'depende dependem varia variam tende tendem converge convergem '
            'diverge divergem aproxima aproximam afasta afastam passa passam '
            'passou cruza cruzam toca tocam corta cortam atinge atingem '
            'alcança alcançam supera superam permanece permanecem continua '
            'continuam continuou mudam mudou trocam vira viram '
            'torna tornam surge surgem aparece aparecem desaparece '
            'desaparecem faltam sobra sobram basta bastam importa '
            'importam ajudam impede impedem garante garantem exige '
            'exigem requer requerem precisam deseja desejam pretende '
            'pretendem buscam tenta tentam consegue conseguem sabe '
            'sabem conhece conhecem entende entendem aprende aprendem '
            'ensina ensinam estuda estudam estudou trabalha trabalham mora '
            'moram vive vivem falam escreve escrevem escreveu lê leem '
            'ouve ouvem vê veem olham pensa pensam acredita acreditam '
            'esperam aguarda aguardam recebe recebem entregou '
            'entregam envia enviam compra compram vende vendem paga pagam '
            'ganha ganham perde perdem vence vencem participa participam '
            'frequenta frequentam assiste assistem realiza realizam produz '
            'produzem gera geram cria criam formam compõe compõem '
            'constitui constituem explica explicam explicou demonstra '
            'demonstram verifica verificam analisa analisam analisou resolve '
            'resolvem resolveu determina determinam encontra encontram '
            'encontrou obtém obtêm avalia avaliam estima estimam compara '
            'comparam relaciona relacionam classifica classificam identifica '
            'identificam enumera enumeram cita citam resume resumem conclui '
            'concluem introduzem introduz propõe propõem oferece oferecem '
            'examina examinam investiga investigam explora exploram considera '
            'consideram observa observam utiliza utilizam usa usam aplica '
            'aplicam desenvolve desenvolvem constrói constroem revisa revisam '
            'pratica praticam exercita exercitam responde respondem respondeu '
            'pergunta perguntam pede pedem solicita solicitam informa '
            'informam avisa avisam lembra lembram esquece esquecem assinala '
            'assinalam completa completam preenche preenchem copia copiam '
            'sublinha sublinham desenha desenham equivalem equivale valem '
            'vale custa custam mede medem pesa pesam dura duram leva levam '
            'chega chegam chega sai saem entra entram voltam ontem hoje '
            'amanhã agora porque pois porém contudo entretanto embora')
        .split(' ')
        .toSet();

/// Imperative verbs: an instruction/exercise line is never a
/// heading, whatever its shape ("1.2 Calcule o limite", "CALCULE O
/// LIMITE DA FUNÇÃO", "Capítulo 1: Resolva os exercícios").
final Set<String> _imperativeVerbs =
    ('calcule calculem resolva resolvam determine determinem encontre '
            'encontrem considere considerem observe observem leia leiam '
            'responda respondam complete completem assinale assinalem marque '
            'marquem escreva escrevam desenhe desenhem construa construam '
            'prove provem demonstre demonstrem verifique verifiquem compare '
            'comparem explique expliquem justifique justifiquem identifique '
            'identifiquem classifique classifiquem relacione relacionem copie '
            'copiem sublinhe sublinhem circule circulem ordene ordenem some '
            'somem subtraia subtraiam multiplique multipliquem divida dividam '
            'simplifique simplifiquem fatore fatorem derive derivem integre '
            'integrem estime estimem avalie avaliem analise analisem '
            'interprete interpretem descreva descrevam defina definam '
            'apresente apresentem mostre mostrem indique indiquem cite citem '
            'enumere enumerem transcreva transcrevam traduza traduzam '
            'preencha preencham selecione selecionem associe associem ligue '
            'liguem pinte pintem recorte recortem cole colem montem '
            'crie criem elabore elaborem produza produzam desenvolva '
            'desenvolvam pesquise pesquisem investigue investiguem discuta '
            'discutam debata debatam reflita reflitam pense pensem imagine '
            'imaginem suponha suponham admita admitam assuma assumam tome '
            'tomem faça façam use usem utilize utilizem aplique apliquem '
            'empregue empreguem siga sigam continue continuem pare parem '
            'comece comecem termine terminem abra abram feche fechem cliquem toquem pressione pressionem arraste arrastem digite '
            'digitem insira insiram informe informem confira confiram revise '
            'revisem corrija corrijam refaça refaçam repita repitam memorize '
            'memorizem decore decorem estude estudem pratique pratiquem treine '
            'treinem resuma resumam sintetize sintetizem organize organizem '
            'planeje planejem prepare preparem entregue entreguem envie '
            'enviem traga tragam leve levem pegue peguem coloque coloquem '
            'retire retirem adicione adicionem remova removam acrescente '
            'acrescentem diminua diminuam aumente aumentem reduza reduzam '
            'transforme transformem converta convertam represente representem '
            'modele modelem simule simulem testem meça meçam pese pesem '
            'conte contem numere numerem rotule rotulem nomeie nomeiem '
            'caracterize caracterizem diferencie diferenciem distinga '
            'distingam reconheça reconheçam perceba percebam note notem '
            'atente atentem evite evitem lembre lembrem esqueça esqueçam '
            'preste prestem ouça ouçam escute escutem assista assistam veja '
            'vejam olhe olhem fale falem diga digam pergunte perguntem '
            'converse conversem aprenda aprendam ensine ensinem trabalhe '
            'trabalhem participe participem realize realizem efetue efetuem '
            'execute executem')
        .split(' ')
        .toSet();

/// Units/quantities: a decimal number followed by one of these is
/// a value, not section numbering ("2.5 Litros de água…", "3.5
/// Toneladas de carga…"), and a quantity+unit phrase in all caps
/// is an announcement, not a title ("DOIS MILHÕES DE PESSOAS").
final Set<String> _quantityUnits =
    ('milhões milhão bilhões bilhão mil reais dólares euros libras pesos '
            'metros quilômetros centímetros milímetros nanômetros '
            'micrômetros hectares acres litros mililitros gramas '
            'quilogramas quilos toneladas graus radianos segundos minutos '
            'horas dias semanas meses anos décadas séculos pessoas alunos '
            'estudantes habitantes moradores funcionários trabalhadores '
            'crianças homens mulheres pontos questões páginas capítulos '
            'itens unidades vezes por cento porcento versões exemplares '
            'cópias vagas leitos assentos quartos casas apartamentos carros '
            'veículos produtos empresas escolas turmas aulas disciplinas '
            'cursos livros textos palavras linhas caracteres bytes kilobytes '
            'megabytes gigabytes terabytes watts quilowatts volts ampères '
            'ohms hertz joules calorias decibéis lumens newtons pascals '
            'kelvin celsius fahrenheit')
        .split(' ')
        .toSet();

final Set<String> _quantityWords =
    ('dois duas três quatro cinco seis sete oito nove dez onze doze treze '
            'catorze quatorze quinze dezesseis dezessete dezoito dezenove '
            'vinte trinta quarenta cinquenta sessenta setenta oitenta '
            'noventa cem cento duzentos trezentos quatrocentos quinhentos '
            'seiscentos setecentos oitocentos novecentos mil metade dobro '
            'triplo dúzia dezenas centenas milhares')
        .split(' ')
        .toSet();

/// Announcement labels that open a note/instruction, not a heading
/// ("ATENÇÃO: LEIA COM CUIDADO", "Aviso: entrega amanhã").
const Set<String> _instructionLabels = {
  'atenção',
  'aviso',
  'alerta',
  'cuidado',
  'lembrete',
  'importante',
};

List<String> _normalizedWords(String value) => value
    .toLowerCase()
    .split(RegExp(r'[\s\-–—/]+'))
    .map(
      (word) => word.replaceAll(RegExp(r'^[^a-zà-öø-ÿ]+|[^a-zà-öø-ÿ]+$'), ''),
    )
    .where((word) => word.isNotEmpty)
    .toList();

/// Past/conditional finite-verb shapes a lexicon cannot list whole
/// ("entregaram", "apresentava", "respondeu", "calculamos").
bool _looksLikeFiniteVerb(String word) {
  const exceptions = {
    'secretaria',
    'padaria',
    'livraria',
    'papelaria',
    'marcenaria',
    'oitava',
    'escrava',
    'museu',
    'programa',
    'programas',
  };
  if (exceptions.contains(word)) return false;
  if (word.length >= 6 &&
      (word.endsWith('aram') ||
          word.endsWith('eram') ||
          word.endsWith('iram'))) {
    return true;
  }
  if (word.length >= 7 && (word.endsWith('ava') || word.endsWith('avam'))) {
    return true;
  }
  if (word.length >= 6 && word.endsWith('ou')) return true;
  if (word.length >= 7 && word.endsWith('eu')) return true;
  if (word.length >= 6 && word.endsWith('iu')) return true;
  if (word.length >= 6 && (word.endsWith('amos') || word.endsWith('emos'))) {
    return true;
  }
  if (word.length >= 8 &&
      (word.endsWith('aria') ||
          word.endsWith('eriam') ||
          word.endsWith('iria'))) {
    return true;
  }
  return false;
}

/// Whether [remainder] (the part after "Capítulo 1:" / "1.2", or a
/// whole all-caps line) reads as a title rather than a sentence or
/// instruction: few words, no sentence punctuation, no finite-verb
/// or imperative marker. Commas, an internal colon and a trailing
/// question mark are title punctuation, not sentence punctuation:
/// "Limites, derivadas e integrais", "Funções: definição e
/// exemplos" and "O que é um limite?" are titles. A comma opening
/// a clause (", que…", ", pois…"), an instruction label
/// ("Atenção: …"), an exercise item ("Exercício 1: …") and a
/// quantity phrase ("Dois milhões de pessoas") are not.
bool _isTitleLike(String remainder, {required int maxWords}) {
  final clean = remainder.trim();
  if (clean.isEmpty) return true;
  if (RegExp(r'[.!…;]').hasMatch(clean)) return false;
  final question = clean.endsWith('?');
  if ('?'.allMatches(clean).length > (question ? 1 : 0)) return false;
  if (clean.endsWith(',') || clean.endsWith(':')) return false;
  final words = clean.split(RegExp(r'\s+'));
  if (words.length > maxWords) return false;
  final normalized = _normalizedWords(clean);
  if (normalized.isEmpty) return false;
  // Copula/existential markers are allowed inside a question title
  // ("O que é um limite?", "Como funciona uma função?").
  const questionAllowed = {
    'é',
    'são',
    'foi',
    'foram',
    'era',
    'existe',
    'existem',
    'significa',
    'representa',
    'corresponde',
    'fica',
    'começa',
    'termina',
    'funciona',
    'vale',
  };
  for (final word in normalized) {
    if (_imperativeVerbs.contains(word)) return false;
    if (_looksLikeFiniteVerb(word)) return false;
    if (_sentenceMarkers.contains(word) &&
        !(question && questionAllowed.contains(word))) {
      return false;
    }
  }
  // Instruction label, with or without its colon.
  if (_instructionLabels.contains(normalized.first)) return false;
  if ((normalized.first == 'nota' ||
          normalized.first == 'observação' ||
          normalized.first == 'dica') &&
      RegExp(r'^\S+\s*:').hasMatch(clean)) {
    return false;
  }
  // Exercise item, not a section: "Exercício 1: …", "Questão 2: …",
  // "Exercícios: calcule…" (imperative already caught above).
  const exerciseWords = {
    'exercício',
    'exercícios',
    'questão',
    'questões',
    'atividade',
    'problema',
    'tarefa',
  };
  if (exerciseWords.contains(normalized.first) &&
      RegExp(r'\d').hasMatch(clean)) {
    return false;
  }
  // Quantity phrase: quantity word directly before a unit.
  for (var i = 0; i + 1 < normalized.length; i++) {
    if (_quantityWords.contains(normalized[i]) &&
        _quantityUnits.contains(normalized[i + 1])) {
      return false;
    }
  }
  // Comma opening a clause, not a list: "Limites, que são…".
  const clauseStarters = {
    'que',
    'onde',
    'quando',
    'pois',
    'porque',
    'mas',
    'porém',
    'contudo',
    'entretanto',
    'logo',
    'portanto',
    'embora',
    'se',
  };
  final rawWords = clean.split(RegExp(r'\s+'));
  for (var i = 0; i + 1 < rawWords.length; i++) {
    if (rawWords[i].endsWith(',')) {
      final next = _normalizedWords(rawWords[i + 1]);
      if (next.isNotEmpty && clauseStarters.contains(next.first)) {
        return false;
      }
    }
  }
  return true;
}

/// Whether a plain-text line is a formula (or a line of one), so a
/// multi-line formula keeps its line breaks as preformatted text
/// instead of being collapsed into a paragraph:
/// "f(x) = x² + 2x + 1", "x = 3.14", LaTeX math, "$$" fences.
///
/// A prose line that merely contains "=" or a backslash is NOT a
/// formula: "Amor = respeito e cuidado", "Nota final = dez pontos"
/// and "O comando \n separa as linhas" stay paragraphs. An
/// equation needs a mathy side (digit, variable, function, Greek
/// or operator structure); a verbal label is fine only against a
/// mathy other side ("área do círculo = π r²").
bool _isFormulaLine(String line) {
  final clean = line.trim();
  if (clean.isEmpty) return false;
  if (clean == r'$$' || clean == r'\[' || clean == r'\]') return true;
  // Windows path / prose backslash escape, never math.
  if (RegExp(r'^[A-Za-z]:\\').hasMatch(clean)) return false;

  final words = clean.split(RegExp(r'\s+'));
  const mathFunctions = {
    'sin',
    'cos',
    'tan',
    'tg',
    'log',
    'ln',
    'lim',
    'max',
    'min',
    'exp',
    'det',
    'sen',
  };
  bool isProseWord(String word) {
    final normalized = word.toLowerCase().replaceAll(
      RegExp(r'^[^a-zà-öø-ÿ]+|[^a-zà-öø-ÿ]+$'),
      '',
    );
    return normalized.length >= 3 && !mathFunctions.contains(normalized);
  }

  final proseWords = words.where(isProseWord).length;

  // LaTeX: only known math commands, and not embedded in a prose
  // sentence ("A fórmula \frac{a}{b} representa a razão…").
  final latexCommands = RegExp(r'\\([a-zA-Z]+)')
      .allMatches(clean)
      .map((m) => m.group(1)!.toLowerCase())
      .toList();
  if (latexCommands.isNotEmpty) {
    const mathCommands = {
      'alpha',
      'beta',
      'gamma',
      'delta',
      'epsilon',
      'theta',
      'lambda',
      'mu',
      'pi',
      'sigma',
      'phi',
      'omega',
      'frac',
      'sqrt',
      'sum',
      'prod',
      'int',
      'lim',
      'infty',
      'leq',
      'geq',
      'neq',
      'approx',
      'times',
      'cdot',
      'div',
      'pm',
      'rightarrow',
      'leftarrow',
      'leftrightarrow',
      'partial',
      'nabla',
      'in',
      'notin',
      'subset',
      'cup',
      'cap',
      'forall',
      'exists',
      'log',
      'ln',
      'sin',
      'cos',
      'tan',
      'exp',
      'max',
      'min',
      'det',
      'text',
      'mathrm',
      'mathbf',
      'left',
      'right',
      'begin',
      'end',
    };
    final allMath = latexCommands.every(mathCommands.contains);
    if (allMath && proseWords <= 2 && words.length <= 14) return true;
    if (!allMath) return false;
    // Math commands inside prose: fall through to the symbol rules
    // below, which will reject on prose density.
  }

  bool sideIsMathy(String side) {
    final s = side.trim();
    if (s.isEmpty) return false;
    if (RegExp(r'\d').hasMatch(s)) return true;
    if (RegExp(r'[π∞√∫∑∏≤≥≠≈±×÷→←↔^_²³α-ωΑ-Ω]').hasMatch(s)) return true;
    if (RegExp(r'\\[a-zA-Z]+').hasMatch(s)) return true;
    // Variable or function call: "x", "f(x)", "a+b", "mc".
    if (RegExp(r'^[A-Za-z](\s*\(.*\))?$').hasMatch(s)) return true;
    if (RegExp(r'^[A-Za-z]{1,3}\s*\(').hasMatch(s)) return true;
    if (RegExp(r'^[A-Za-z0-9\s+\-*/().,]+$').hasMatch(s) &&
        RegExp(r'[+\-*/()]').hasMatch(s) &&
        !s.split(RegExp(r'\s+')).any(isProseWord)) {
      return true;
    }
    return false;
  }

  final hasRelation = RegExp(r'[=<>≤≥≠≈]').hasMatch(clean);
  if (hasRelation) {
    if (words.length > 14 || proseWords > 3) return false;
    final sides = clean.split(RegExp(r'[=<>≤≥≠≈]+'));
    if (sides.length < 2) return false;
    final mathySides = sides.where(sideIsMathy).length;
    // Both sides verbal ("Amor = respeito") is prose; one mathy
    // side against a short verbal label is a formula.
    return mathySides >= 1 && sides.every((s) => s.trim().isNotEmpty);
  }

  final hasMathSymbol = RegExp(r'[√∫∑∏π∞±×÷→←↔^²³]').hasMatch(clean);
  if (hasMathSymbol &&
      words.length <= 12 &&
      proseWords <= 3 &&
      (RegExp(r'\d').hasMatch(clean) ||
          RegExp(r'(^|\s)[A-Za-z](\s|$|\(|²|³)').hasMatch(clean) ||
          RegExp(r'[π∞√∫∑∏]').hasMatch(clean))) {
    return true;
  }
  // Numeric table/matrix row: mostly digits and separators. A row
  // of years ("2024 2025 2026") is a list of years, not a matrix.
  if (RegExp(r'^[\d\s.,+\-*/()|]+$').hasMatch(clean) &&
      RegExp(r'\d').allMatches(clean).length >= 3) {
    final tokens = clean.split(RegExp(r'\s+'));
    final allYears = tokens.every((t) => RegExp(r'^(19|20)\d\d$').hasMatch(t));
    return !allYears;
  }
  return false;
}

bool _endsSentence(String line) =>
    RegExp(r'[.!?…]["”»)\]]*$').hasMatch(line.trim());

bool _startsUpperOrDigit(String line) =>
    RegExp(r'^\s*["“«(\[]?[A-ZÀ-ÖØ-Þ0-9]').hasMatch(line);

/// Nível de cabeçalho detectado numa linha de texto corrido (sem
/// blocos do servidor), ou 0. Conservador, espelhando
/// `plainTextHeadingLevel` do servidor: "Capítulo 1: …" exige
/// separador depois do número ("Capítulo 1 Limites…" e "Capítulo 1
/// aborda…" são parágrafo), numeração decimal exige título
/// capitalizado sem verbo/imperativo/unidade ("3.14 é uma
/// aproximação…", "2.5 Litros de água…", "1.2 Calcule o limite…"
/// são parágrafo) e caixa alta só curta e sem instrução/verbo/
/// quantidade ("INTRODUÇÃO AOS LIMITES"; "CALCULE O LIMITE DA
/// FUNÇÃO" e "DOIS MILHÕES DE PESSOAS" são parágrafo). Vírgula,
/// dois-pontos interno e "?" final são pontuação de título
/// ("Limites, derivadas e integrais", "O que é um limite?"). Os
/// níveis já nascem sob o título H2 da tela (3–6).
int _plainTextHeadingLevel(String line) {
  final clean = line.trim();
  final markdown = RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(clean);
  if (markdown != null) {
    return (markdown.group(1)!.length + 2).clamp(3, 6);
  }
  if (clean.length > 160) return 0;
  if (RegExp(r'[.!…]$').hasMatch(clean)) return 0;
  final chapter = RegExp(
    r'^(cap[ií]tulo|unidade|parte|se[çc][ãa]o|aula|m[óo]dulo)\s+'
    r'(\d{1,3}|[ivxlcdm]+)\s*(?:[:.\-–—)]\s*(.+))?$',
    caseSensitive: false,
  ).firstMatch(clean);
  if (chapter != null) {
    final rest = chapter.group(3);
    if (rest == null || _isTitleLike(rest, maxWords: 10)) return 3;
    return 0;
  }
  final decimal = RegExp(r'^(\d{1,2}(?:\.\d{1,2}){1,3})[.)]?\s+(.+)$')
      .firstMatch(clean);
  if (decimal != null) {
    final rest = decimal.group(2)!.trim();
    final firstLetter = RegExp(r'[A-Za-zÀ-ÖØ-öø-ÿ]').firstMatch(rest);
    final startsCapitalised =
        firstLetter != null &&
        firstLetter.group(0) == firstLetter.group(0)!.toUpperCase() &&
        firstLetter.start <= 1;
    final normalized = _normalizedWords(rest);
    final firstWord = normalized.isEmpty ? '' : normalized.first;
    const valueStarters = {
      'de',
      'para',
      'em',
      'no',
      'na',
      'nos',
      'nas',
      'com',
      'por',
      'pelo',
      'pela',
      'pelos',
      'pelas',
      'ao',
      'à',
      'aos',
      'às',
      'do',
      'da',
      'dos',
      'das',
      'num',
      'numa',
      'sobre',
      'sob',
      'entre',
      'após',
      'antes',
      'durante',
      'desde',
      'até',
      'contra',
      'segundo',
      'conforme',
      'sem',
      'que',
      'se',
      'já',
      'ainda',
      'também',
      'apenas',
      'somente',
      'cerca',
      'aproximadamente',
      'quase',
      'mais',
      'menos',
      'muito',
      'pouco',
      'assim',
      'então',
      'depois',
      'agora',
      'hoje',
      'ontem',
      'amanhã',
      'isso',
      'isto',
      'esse',
      'essa',
      'este',
      'esta',
      'aquele',
      'aquela',
      'ele',
      'ela',
      'eles',
      'elas',
      'você',
      'vocês',
      'nós',
      'eu',
    };
    const interrogatives = {
      'como',
      'quando',
      'onde',
      'qual',
      'quais',
      'quem',
      'quanto',
      'quanta',
      'quantos',
      'quantas',
    };
    final question = rest.endsWith('?');
    if (startsCapitalised &&
        !_quantityUnits.contains(firstWord) &&
        !valueStarters.contains(firstWord) &&
        !(interrogatives.contains(firstWord) && !question) &&
        _isTitleLike(rest, maxWords: 9)) {
      return (decimal.group(1)!.split('.').length + 2).clamp(3, 6);
    }
    return 0;
  }
  final letters = clean.replaceAll(RegExp(r'[^A-Za-zÀ-ÖØ-öø-ÿ]'), '');
  final words = clean.split(RegExp(r'\s+'));
  if (clean.length <= 56 &&
      words.length <= 6 &&
      letters.length >= 8 &&
      letters == letters.toUpperCase() &&
      !RegExp(r'[.!…;=]').hasMatch(clean) &&
      !RegExp(r'\d').hasMatch(clean) &&
      _isTitleLike(clean.toLowerCase(), maxWords: 6)) {
    if (clean.endsWith('?')) {
      final normalized = _normalizedWords(clean);
      const interrogativeOpeners = {
        'como',
        'quando',
        'onde',
        'qual',
        'quais',
        'quem',
        'quanto',
        'quanta',
        'quantos',
        'quantas',
      };
      final opensInterrogative =
          normalized.isNotEmpty &&
          (interrogativeOpeners.contains(normalized.first) ||
              (normalized.length >= 2 &&
                  normalized.first == 'o' &&
                  normalized[1] == 'que') ||
              (normalized.length >= 2 &&
                  normalized.first == 'por' &&
                  normalized[1] == 'que'));
      if (!opensInterrogative) return 0;
    }
    return 3;
  }
  return 0;
}

/// Fallback sem blocos do servidor: quebra o texto corrido em
/// blocos — nunca um nó gigante. Espelha `_parseLines` do servidor.
///
/// A separação de parágrafos é LOCAL, linha a linha — nunca um
/// interruptor global "tem linha em branco", que fundia todos os
/// parágrafos de `\n` simples de um texto misto num bloco gigante:
/// linha em branco sempre separa; linha que termina frase seguida
/// de linha que abre outra (maiúscula/dígito/aspas) separa, em
/// qualquer parte do documento; uma sequência de linhas curtas
/// autônomas é um bloco por linha; linhas quebradas (continuação
/// em minúscula, ou linha anterior sem fim de frase) juntam num
/// parágrafo só. Linha com cara de cabeçalho no MEIO de um
/// parágrafo continua parágrafo; na borda do grupo, numa pilha de
/// cabeçalhos ou entre parágrafos autônomos completos, é cabeçalho.
///
/// Os níveis detectados são re-nivelados sob o H2 do título: o
/// mais raso vira 3 e nenhum nível é pulado.
List<_LongTextBlock> _longTextBlocksFromPlainText(String text) {
  if (text.trim().isEmpty) return const [];
  final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lines = <String>[];
  final blankBefore = <bool>[];
  var pendingBlank = true;
  for (final raw in normalized.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) {
      pendingBlank = true;
      continue;
    }
    lines.add(line);
    blankBefore.add(pendingBlank);
    pendingBlank = false;
  }
  if (lines.isEmpty) return const [];

  final detected = [for (final line in lines) _plainTextHeadingLevel(line)];
  final markdown = [
    for (final line in lines) RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(line),
  ];
  final bullet = [
    for (final line in lines) RegExp(r'^[-*•]\s+(.+)$').firstMatch(line),
  ];
  final numbered = [
    for (final line in lines)
      RegExp(r'^(\d{1,3})[.)]\s+(.+)$').firstMatch(line),
  ];
  final formula = [for (final line in lines) _isFormulaLine(line)];

  final groupOf = <int>[];
  var group = -1;
  for (var i = 0; i < lines.length; i++) {
    if (i == 0 || blankBefore[i]) group++;
    groupOf.add(group);
  }
  final groupLines = <int, List<int>>{};
  for (var i = 0; i < lines.length; i++) {
    groupLines.putIfAbsent(groupOf[i], () => []).add(i);
  }
  bool isStandaloneGroup(int g) {
    final members = groupLines[g]!;
    if (members.length < 2) return false;
    const continuationEnders = {
      'de',
      'da',
      'do',
      'das',
      'dos',
      'e',
      'ou',
      'que',
      'com',
      'para',
      'por',
      'a',
      'o',
      'as',
      'os',
      'um',
      'uma',
      'em',
      'no',
      'na',
      'ao',
      'à',
      'se',
      'como',
      'quando',
      'onde',
    };
    for (final i in members) {
      final text = lines[i];
      if (text.length > 90) return false;
      if (!_startsUpperOrDigit(text) &&
          markdown[i] == null &&
          bullet[i] == null &&
          !formula[i]) {
        return false;
      }
      if (RegExp(r'[,;:(\-–—]$').hasMatch(text)) return false;
      final words = _normalizedWords(text);
      if (words.isNotEmpty && continuationEnders.contains(words.last)) {
        return false;
      }
    }
    return true;
  }

  final standaloneGroup = {
    for (final g in groupLines.keys) g: isStandaloneGroup(g),
  };

  bool headingEligible(int i) {
    if (detected[i] == 0) return false;
    final members = groupLines[groupOf[i]]!;
    if (i == members.first || i == members.last) return true;
    if (detected[i - 1] > 0 || markdown[i - 1] != null) return true;
    if (i + 1 < lines.length &&
        (detected[i + 1] > 0 || markdown[i + 1] != null)) {
      return true;
    }
    if (members.length >= 4 && _endsSentence(lines[i - 1])) return true;
    if (standaloneGroup[groupOf[i]]! && members.length >= 4) return true;
    return false;
  }

  final blocks = <_LongTextBlock>[];
  var paragraph = <String>[];
  var formulaLines = <String>[];

  void flushParagraph() {
    if (paragraph.isEmpty) return;
    final joined = paragraph.join(' ');
    paragraph = <String>[];
    for (final chunk in _splitLongParagraph(joined)) {
      blocks.add(_longTextBlock('paragraph', chunk));
    }
  }

  void flushFormula() {
    if (formulaLines.isEmpty) return;
    final joined = formulaLines.join('\n');
    formulaLines = <String>[];
    for (final chunk in _splitPreformatted(joined)) {
      blocks.add(_longTextBlock('preformatted', chunk));
    }
  }

  void flushAll() {
    flushParagraph();
    flushFormula();
  }

  void addHeading(String headingText, int level) {
    // Heading longo reparte: papel/nível só no primeiro pedaço,
    // continuação é parágrafo (idem `_expandLongTextBlocks`).
    final chunks = _splitLongParagraph(headingText);
    for (var i = 0; i < chunks.length; i++) {
      blocks.add(
        i == 0
            ? _longTextBlock('heading', chunks[i], level: level)
            : _longTextBlock('paragraph', chunks[i]),
      );
    }
  }

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (blankBefore[i] && i > 0) flushAll();
    if (markdown[i] != null) {
      flushAll();
      addHeading(markdown[i]!.group(2)!.trim(), detected[i]);
    } else if (bullet[i] != null) {
      flushAll();
      blocks.add(_longTextBlock('listItem', bullet[i]!.group(1)!.trim()));
    } else if (numbered[i] != null) {
      flushAll();
      blocks.add(
        _longTextBlock(
          'listItem',
          numbered[i]!.group(2)!.trim(),
          ordered: true,
          listIndex: int.parse(numbered[i]!.group(1)!),
        ),
      );
    } else if (formula[i]) {
      flushParagraph();
      formulaLines.add(line);
    } else if (headingEligible(i)) {
      flushAll();
      addHeading(line, detected[i]);
    } else {
      flushFormula();
      final previous = paragraph.isEmpty ? null : paragraph.last;
      final aroundQuotedHeading =
          detected[i] > 0 || (i > 0 && detected[i - 1] > 0);
      if (previous != null &&
          !aroundQuotedHeading &&
          (standaloneGroup[groupOf[i]]! ||
              (_endsSentence(previous) && _startsUpperOrDigit(line)))) {
        flushParagraph();
      }
      paragraph.add(line);
    }
  }
  flushAll();

  // Re-nivela sob o H2 do título: o mais raso vira 3, sem pular.
  final headingLevels = [
    for (final block in blocks)
      if (block.kind == 'heading') block.level,
  ];
  if (headingLevels.isEmpty) return blocks;
  final shallowest = headingLevels.reduce((a, b) => a < b ? a : b);
  var previous = 2;
  return [
    for (final block in blocks)
      if (block.kind == 'heading')
        _longTextBlock(
          'heading',
          block.text,
          level: () {
            var level = (block.level - shallowest + 3).clamp(3, 6);
            if (level > previous + 1) level = previous + 1;
            previous = level;
            return level;
          }(),
        )
      else
        block,
  ];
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
      final style = _headingStyle(context, level);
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

      if (label != null) {
        // Com rótulo explícito, os textos internos são excluídos
        // para não serem lidos de novo fora do botão — e o foco de
        // teclado do InkWell interno é religado no nó nomeado
        // (AcessiliaFocusLinkedControl): sem religar, o Tab pousava
        // no InkWell excluído e o leitor ficava silencioso, como no
        // switch. O contorno de foco continua por fora do card.
        return AcessiliaFocusLinkedControl(
          label: label,
          hint: hint,
          headingLevel: null,
          enabled: true,
          liveRegion: false,
          selected: null,
          onTap: onTap,
          buildControl: (focusNode) => VisibleFocusOutline(
            child: Card(
              elevation: elevation,
              margin: margin,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                focusNode: focusNode,
                onTap: onTap,
                child: content,
              ),
            ),
          ),
        );
      }
      // Sem rótulo, o nome vem do texto interno: `container: true`
      // (o mesmo padrão do ButtonStyleButton) funde nome, papel de
      // botão, foco e ação de toque num nó só — o foco do InkWell
      // funde aqui e o nó ganha isFocused no Tab (teste etapa F).
      // MergeSemantics aqui duplicava: o nó focável do InkWell não
      // funde e sobrava um segundo nó com o mesmo nome, sem papel
      // de botão.
      return VisibleFocusOutline(
        child: Card(
          elevation: elevation,
          margin: margin,
          clipBehavior: Clip.antiAlias,
          child: Semantics(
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
            // Selecionado: fundo primaryContainer pede texto/ícone em
            // onPrimaryContainer. Sem isto o corpo herdava onSurface
            // sobre esse fundo — em alto contraste escuro, branco
            // sobre o contêiner claro (ilegível, guideline reprovava).
            child: DefaultTextStyle.merge(
              style: TextStyle(
                color: selected ? scheme.onPrimaryContainer : null,
              ),
              child: IconTheme.merge(
                data: IconThemeData(
                  color: selected ? scheme.onPrimaryContainer : null,
                ),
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
                                  ?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    // titleMedium traz onSurface explícito:
                                    // o merge acima não o sobrescreve.
                                    color: selected
                                        ? scheme.onPrimaryContainer
                                        : null,
                                  ),
                            ),
                          ),
                          if (subtitle != null &&
                              subtitle.isNotEmpty) ...<Widget>[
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
        // Reflow (320px com texto a 200%): o trailing de status ao
        // lado do título consumia o tile inteiro ("Trailing widget
        // consumes the entire tile width") e espremia o título.
        // Em largura estreita com texto ampliado o status desce para
        // baixo do subtítulo — mesmo empilhamento da variante
        // heading — e o título fica com a largura toda. A semântica
        // não muda: continua fundido no nó único do item, na ordem
        // título, subtítulo, status.
        return LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final stackTrailing =
                trailing != null &&
                constraints.maxWidth.isFinite &&
                constraints.maxWidth < 480 &&
                textScale >= 1.3;
            Widget tile = ListTile(
              focusNode: focusNode,
              title: Text(title),
              subtitle: stackTrailing
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (subtitle != null && subtitle.isNotEmpty) ...[
                          Text(subtitle),
                          const SizedBox(height: 4),
                        ],
                        trailing,
                      ],
                    )
                  : subtitle != null
                  ? Text(subtitle)
                  : null,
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
              leading: leading == null
                  ? null
                  : ExcludeSemantics(child: leading),
              trailing: stackTrailing ? null : trailing,
              onTap: enabled ? onTap : null,
              enabled: enabled,
              selected: selected,
              // Estado selecionado não é só cor: o ListTile anuncia
              // "selected" via semântica e ganha fundo + contorno. O
              // texto/ícone sobre primaryContainer é
              // onPrimaryContainer — o padrão do ListTile é primary,
              // que reprova a guideline de contraste nesse fundo,
              // sobretudo em alto contraste.
              selectedColor: scheme.onPrimaryContainer,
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
          },
        );
      }

      if (label != null && onTap != null) {
        // Item acionável com rótulo próprio (com ou sem
        // headingLevel): UM nó nomeado (botão, e cabeçalho quando
        // headingLevel > 0) com o foco de teclado do ListTile
        // interno religado nele — ver _FocusLinkedControl. Antes o
        // Semantics rotulado excluía o tile e o Tab pousava no tile
        // sem o nó nomeado ganhar isFocused: silêncio no leitor.
        return AcessiliaFocusLinkedControl(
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
    // Texto longo de leitura (conteúdo do material): UM nó de
    // semântica por parágrafo/cabeçalho/item, nunca o material
    // inteiro num Text gigante que o leitor só ouve todo ou pula
    // todo. `blocks` é a lista estruturada do servidor
    // ({kind, text, level, ordered, listIndex, listDepth}, do HTML
    // processado); sem ela (cache/tela antiga) o `text` corrido é
    // quebrado aqui em parágrafos com cabeçalhos detectados. Um
    // primeiro bloco igual ao `title` é descartado: o título já é o
    // cabeçalho da tela e não pode ser lido duas vezes.
    //
    // Selecionável via SelectionArea (arrastar/toque longo copia,
    // inclusive atravessando parágrafos) com UMA parada de Tab para
    // a região inteira — SelectableText por parágrafo viraria campo
    // de texto na semântica e uma parada de Tab por parágrafo. Cada
    // bloco tem Semantics(container: true): sem isso a SelectionArea
    // funde os parágrafos vizinhos num nó só de novo.
    'AccessibleLongText': (BuildContext context, DataSource source) {
      final title = source.v<String>(<Object>['title']) ?? '';
      var blocks = _longTextBlocksFromSource(source);
      if (blocks.isEmpty) {
        blocks = _longTextBlocksFromPlainText(
          source.v<String>(<Object>['text']) ?? '',
        );
      }
      if (blocks.isNotEmpty &&
          title.trim().isNotEmpty &&
          _normalizedTitleCompare(blocks.first.text) ==
              _normalizedTitleCompare(title)) {
        blocks = blocks.sublist(1);
      }
      // Nenhum nó gigante, mesmo com bloco longo de cache antigo:
      // parágrafo/item/citação/pré-formatado são repartidos aqui.
      blocks = _expandLongTextBlocks(blocks);
      if (blocks.isEmpty) return const SizedBox.shrink();

      final theme = Theme.of(context);
      final bodyStyle = theme.textTheme.bodyLarge?.copyWith(height: 1.5);
      final children = <Widget>[];
      for (var i = 0; i < blocks.length; i++) {
        final block = blocks[i];
        final isHeading = block.kind == 'heading';
        final Widget content = switch (block.kind) {
          'heading' => Semantics(
            container: true,
            header: true,
            headingLevel: block.level.clamp(3, 6),
            child: Text(block.text, style: _headingStyle(context, block.level)),
          ),
          'listItem' => Semantics(
            container: true,
            child: Padding(
              padding: EdgeInsets.only(left: 16.0 * (block.listDepth + 1)),
              child: Text(
                // Ordenado sem índice conhecido: sem número, nunca
                // um "0." inventado.
                block.ordered
                    ? (block.listIndex != null
                          ? '${block.listIndex}. ${block.text}'
                          : block.text)
                    : '• ${block.text}',
                style: bodyStyle,
              ),
            ),
          ),
          // Citação: a barra lateral/italico são só visuais, então o
          // papel vai no rótulo ("Citação: ...") com o filho fora da
          // semântica para não ler duas vezes; o texto continua
          // selecionável na SelectionArea.
          'blockquote' => Semantics(
            container: true,
            label: 'Citação: ${block.text}',
            child: ExcludeSemantics(
              child: Container(
                padding: const EdgeInsets.only(left: 12),
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: theme.colorScheme.primary,
                      width: 3,
                    ),
                  ),
                ),
                child: Text(
                  block.text,
                  style: bodyStyle?.copyWith(fontStyle: FontStyle.italic),
                ),
              ),
            ),
          ),
          'preformatted' => Semantics(
            container: true,
            child: Text(
              block.text,
              style: bodyStyle?.copyWith(fontFamily: 'monospace'),
            ),
          ),
          _ => Semantics(
            container: true,
            child: Text(block.text, style: bodyStyle),
          ),
        };
        children.add(
          Padding(
            padding: EdgeInsets.only(
              top: isHeading && i > 0 ? 12 : 0,
              bottom: 12,
            ),
            child: content,
          ),
        );
      }
      return SelectionArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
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

    // Seletor de valor fechado (função, status, UF, formato,
    // instituição/campus vindos do servidor): lista de opções em vez
    // de texto livre digitado de memória, que só falhava no servidor.
    // `options`: lista de mapas value/label (ou de textos, quando
    // valor e rótulo são o mesmo). O valor emitido é sempre o `value`
    // da opção escolhida; o valor inicial casa por value OU label,
    // sem diferenciar maiúsculas (telas antigas mandavam o nome).
    'AccessibleSelectField': (BuildContext context, DataSource source) {
      return _AccessibleSelectField(
        label: source.v<String>(<Object>['label']) ?? '',
        hint: source.v<String>(<Object>['hint']),
        helperText: source.v<String>(<Object>['helperText']),
        initialValue: source.v<String>(<Object>['initialValue']) ?? '',
        options: _selectOptionsFromSource(source),
        required: source.v<bool>(<Object>['required']) ?? false,
        enabled: source.v<bool>(<Object>['enabled']) ?? true,
        onChanged: source.handler(
          <Object>['onChanged'],
          (HandlerTrigger trigger) =>
              (String value) => trigger(<String, Object>{'value': value}),
        ),
      );
    },
    // Seletor múltiplo de valores fechados (funções do usuário):
    // uma caixa de seleção por opção, estado marcado anunciado em
    // cada uma. O valor inicial e o emitido são os `value`s
    // separados por vírgula — o mesmo formato que o formulário de
    // texto livre já mandava, sem mudar o contrato com o servidor.
    'AccessibleMultiSelectField': (BuildContext context, DataSource source) {
      return _AccessibleMultiSelectField(
        label: source.v<String>(<Object>['label']) ?? '',
        helperText: source.v<String>(<Object>['helperText']),
        initialValue: source.v<String>(<Object>['initialValue']) ?? '',
        options: _selectOptionsFromSource(source),
        required: source.v<bool>(<Object>['required']) ?? false,
        enabled: source.v<bool>(<Object>['enabled']) ?? true,
        onChanged: source.handler(
          <Object>['onChanged'],
          (HandlerTrigger trigger) =>
              (String value) => trigger(<String, Object>{'value': value}),
        ),
      );
    },
    // Interruptor: UM nó semântico com título, subtítulo, estado
    // ligado/desligado e ação de toque. O SwitchListTile sozinho
    // deixava dois nós (o tile rotulado e o Switch sem nome, porque o
    // nó focável do Switch não funde no MergeSemantics dele), então a
    // semântica interna é excluída e o nó único fica aqui fora. O
    // foco de teclado do tile é religado nesse nó
    // (AcessiliaFocusLinkedControl com toggled, sem papel de botão):
    // sem religar, o Tab pousava no tile excluído e o leitor ficava
    // silencioso no switch focado (etapa F, como botão/lista/
    // checkbox já faziam).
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
      // Sem handler não há o que alternar: desabilitado de verdade
      // (sem parada de Tab nem ação de foco), como no botão.
      final effectiveEnabled = enabled && onChanged != null;

      // SwitchListTile não tem mais `focusColor` (removido no Flutter
      // atual): o foco de teclado aparece pelo overlayColor no estado
      // focused + contorno forte do VisibleFocusOutline.
      return AcessiliaFocusLinkedControl(
        label: subtitle == null || subtitle.isEmpty
            ? title
            : '$title\n$subtitle',
        hint: null,
        headingLevel: null,
        enabled: effectiveEnabled,
        liveRegion: false,
        selected: null,
        isButton: false,
        toggled: value,
        onTap: effectiveEnabled ? () => onChanged(!value) : null,
        buildControl: (focusNode) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: VisibleFocusOutline(
            borderRadius: BorderRadius.circular(8),
            child: SwitchListTile(
              focusNode: focusNode,
              title: Text(title),
              subtitle: subtitle != null ? Text(subtitle) : null,
              value: value,
              onChanged: effectiveEnabled ? onChanged : null,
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
      final isLoadingArg = source.v<bool>(<Object>['isLoading']) ?? false;
      final headingLevel = (source.v<int>(<Object>['headingLevel']) ?? 0).clamp(
        0,
        6,
      );
      // Carregando é DESTE botão, não de todos do mesmo tipo: a
      // tela manda `busyKey` (endpoint/URL) no botão e no evento,
      // e a página publica as chaves em andamento no escopo. Sem
      // chave (tela antiga em cache) ou sem chave no escopo (ação
      // disparada sem botão, ex.: Enter no login), vale o estado
      // por tipo, como antes.
      final busyKey = source.v<String>(<Object>['busyKey']);
      final busyKeys =
          AcessiliaBusyScope.maybeOf(context)?.busyKeys ?? const <String>{};
      final isLoading =
          isLoadingArg &&
          (busyKey == null || busyKeys.isEmpty || busyKeys.contains(busyKey));
      // Outro botão do mesmo tipo está em andamento: este aguarda
      // desabilitado (focável), sem fingir que também carrega.
      final waitingOther = isLoadingArg && !isLoading;

      final Widget buttonChild = Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (isLoading) ...<Widget>[
            // Spinner decorativo: quem anuncia "carregando" é o
            // próprio botão (hint + liveRegion abaixo), uma vez só.
            // Com semanticsLabel aqui sobrava um segundo nó
            // "Carregando" solto, sem dizer de qual botão.
            const ExcludeSemantics(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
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

      final VoidCallback? action = enabled && !isLoadingArg ? onPressed : null;
      // Em andamento o botão é aria-disabled FOCÁVEL: o controle
      // interno recebe uma guarda que anuncia (nunca null, que
      // tiraria o foco de quem acabou de apertar o botão e o
      // jogaria para o começo da tela). A semântica diz
      // desabilitado + carregando; Enter/Espaço só reanuncia.
      final VoidCallback? controlAction =
          action ??
          (enabled && isLoadingArg
              ? () => announceToScreenReader(
                  context,
                  isLoading
                      ? 'Carregando, aguarde. Esta ação já está '
                            'em andamento.'
                      : 'Aguarde a ação em andamento terminar '
                            'para usar este botão.',
                )
              : null);
      final muted = enabled && isLoadingArg;
      Widget buildButton(FocusNode? focusNode) => switch (variant) {
        'outlined' => OutlinedButton(
          focusNode: focusNode,
          onPressed: controlAction,
          style: accessibleButtonStyle(context, muted: muted),
          child: buttonChild,
        ),
        'text' => TextButton(
          focusNode: focusNode,
          onPressed: controlAction,
          style: accessibleButtonStyle(
            context,
            minimumSize: const Size(64, 48),
            muted: muted,
          ),
          child: buttonChild,
        ),
        _ => ElevatedButton(
          focusNode: focusNode,
          onPressed: controlAction,
          style: accessibleButtonStyle(context, muted: muted),
          child: buttonChild,
        ),
      };
      final busyHint = isLoading
          ? 'Carregando, aguarde'
          : waitingOther
          ? 'Aguarde a ação em andamento terminar'
          : hint;

      if (label.isNotEmpty) {
        // UM nó semântico nomeado (botão, e cabeçalho quando
        // headingLevel > 0) com o foco de teclado do botão interno
        // religado nele: ver AcessiliaFocusLinkedControl. Sem
        // religar, o Tab pousava no botão excluído da semântica e o
        // leitor ficava silencioso; e um Semantics(hint:) solto em
        // volta do botão perdia o hint na transição para
        // carregando/desabilitado — o estado tem de morar no
        // próprio nó do botão.
        return AcessiliaFocusLinkedControl(
          label: label,
          hint: busyHint,
          headingLevel: headingLevel > 0 ? headingLevel : null,
          enabled: action != null,
          // Foco preservado durante o andamento (aria-disabled):
          // quem apertou continua no botão, ouvindo o estado.
          focusableWhenDisabled: enabled && isLoadingArg,
          liveRegion: isLoading,
          selected: null,
          onTap: action,
          buildControl: buildButton,
        );
      }
      final Widget button = buildButton(null);
      if (hint == null && !isLoadingArg) return button;
      return Semantics(
        enabled: action != null,
        focusable: enabled && isLoadingArg ? true : null,
        hint: busyHint,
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

  /// Erro de conjunto apontado pela página neste campo (ex.:
  /// término anterior ao início): mora aqui como hint +
  /// inválido + texto visível, e some quando a pessoa edita.
  String? _externalError;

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
        widget.kind == 'newpassword' ||
        lowerLabel.contains('senha');
  }

  /// Campo de senha NOVA (troca/reset): o gerenciador de senhas
  /// deve oferecer gerar/salvar, não preencher a senha atual.
  bool get _isNewPassword {
    final lowerLabel = widget.label.toLowerCase();
    return widget.kind == 'newpassword' ||
        lowerLabel.contains('nova senha') ||
        lowerLabel.contains('confirmar');
  }

  bool get _isName =>
      widget.kind == 'name' || widget.label.toLowerCase().contains('nome');

  bool get _isPhone =>
      widget.kind == 'phone' || widget.label.toLowerCase().contains('telefone');

  bool get _isDate => widget.kind == 'date';
  bool get _isUrl => widget.kind == 'url';
  bool get _isInteger => widget.kind == 'integer';

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: _isDate ? _displayDate(widget.initialValue) : widget.initialValue,
    );
    _registration = AcessiliaFormFieldRegistration(
      label: widget.label,
      focusNode: _focusNode,
      validate: () => _validate(_controller.text),
      isPassword: _isPassword,
      isEmail: _isEmail,
    );
    _registration.showError = () {
      if (mounted && !_errorVisible && _validate(_controller.text) != null) {
        setState(() => _errorVisible = true);
      }
    };
    _registration.setExternalError = (error) {
      if (!mounted || _externalError == error) return;
      setState(() {
        _externalError = error;
        if (error != null) _errorVisible = true;
      });
    };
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
    final nextInitial = _isDate
        ? _displayDate(widget.initialValue)
        : widget.initialValue;
    if (widget.initialValue != oldWidget.initialValue &&
        nextInitial != _controller.text &&
        !_focusNode.hasFocus) {
      // Depois do frame: trocar o texto do controlador durante o
      // build notifica o Form (setState durante build) — era o que
      // acontecia ao recarregar a tela com o campo editado.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            !_focusNode.hasFocus &&
            _controller.text != nextInitial) {
          _controller.text = nextInitial;
        }
      });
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
    } else if (_isDate && text.isNotEmpty && _parseDateValue(text) == null) {
      error =
          'Informe uma data válida no campo ${widget.label}, '
          'no formato dia/mês/ano. Ex.: 01/02/2026.';
    } else if (_isUrl && text.isNotEmpty && !_looksLikeUrl(text)) {
      error =
          'Informe um endereço válido no campo ${widget.label}, '
          'começando com https:// ou http://.';
    } else if (_isInteger &&
        text.isNotEmpty &&
        !RegExp(r'^\d+$').hasMatch(text)) {
      error = 'Informe só números no campo ${widget.label}.';
    } else if (widget.minLength != null &&
        text.isNotEmpty &&
        text.length < widget.minLength!) {
      error =
          'O campo ${widget.label} precisa de pelo menos '
          '${widget.minLength} caracteres.';
    } else {
      // Sem erro próprio, vale o erro de conjunto da página
      // (término antes do início), associado a este campo.
      error = _externalError;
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
    // O erro de conjunto antigo cai: a página revalida no envio.
    if (!_errorVisible || _externalError != null) {
      setState(() {
        _errorVisible = true;
        _externalError = null;
      });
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

  /// Abre o calendário do sistema e escreve a data escolhida no
  /// campo, no formato dia/mês/ano, emitindo o mesmo fieldChanged
  /// de uma digitação. O foco volta ao campo ao fechar.
  Future<void> _pickDate() async {
    final current = _parseDateValue(_controller.text) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: widget.label,
      fieldLabelText: widget.label,
      fieldHintText: 'dia/mês/ano',
      cancelText: 'Cancelar',
      confirmText: 'Confirmar data',
    );
    if (!mounted) return;
    if (picked != null) {
      final text = _formatDateValue(picked);
      _controller.text = text;
      _handleChanged(text);
    }
    _focusNode.requestFocus();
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
      autofillHints = _isNewPassword
          ? const <String>[AutofillHints.newPassword]
          : const <String>[AutofillHints.password];
    } else if (_isName) {
      keyboardType = TextInputType.name;
      autofillHints = const <String>[AutofillHints.name];
    } else if (_isPhone) {
      keyboardType = TextInputType.phone;
      autofillHints = const <String>[AutofillHints.telephoneNumber];
    } else if (_isDate) {
      keyboardType = TextInputType.datetime;
      autofillHints = null;
    } else if (_isUrl) {
      keyboardType = TextInputType.url;
      autofillHints = const <String>[AutofillHints.url];
    } else if (_isInteger || widget.kind == 'number') {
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
                      NamedIconButton(
                        // Nome por campo: tela com senha atual + nova
                        // + confirmação não pode ter três botões
                        // "Mostrar senha" idênticos no leitor.
                        name:
                            '${_passwordVisible ? 'Ocultar' : 'Mostrar'} '
                            '${widget.label.replaceAll(RegExp(r'\s*\([^)]*\)'), '').trim().toLowerCase()}',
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
                : _isDate
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (widget.suffixIcon != null) widget.suffixIcon!,
                      // Calendário como alternativa a digitar a data:
                      // botão nomeado com o campo a que pertence.
                      NamedIconButton(
                        name: 'Escolher data no calendário: ${widget.label}',
                        icon: const ExcludeSemantics(
                          child: Icon(Icons.calendar_month_outlined),
                        ),
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: widget.enabled ? _pickDate : null,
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

/// Opção de seletor fechado: [value] é o que vai para o servidor,
/// [label] é o que a pessoa lê/ouve.
typedef _SelectOption = ({String value, String label});

/// Lê `options` do RFW: lista de mapas value/label ou de textos.
/// Campo a campo pelo caminho de chaves (leituras compostas disparam a
/// asserção do RFW e derrubam a tela).
List<_SelectOption> _selectOptionsFromSource(DataSource source) {
  final options = <_SelectOption>[];
  if (!source.isList(<Object>['options'])) return options;
  for (var i = 0; i < source.length(<Object>['options']); i++) {
    if (source.isMap(<Object>['options', i])) {
      final value = source.v<String>(<Object>['options', i, 'value']) ?? '';
      final label = source.v<String>(<Object>['options', i, 'label']) ?? value;
      if (value.isNotEmpty) options.add((value: value, label: label));
    } else {
      final text = source.v<String>(<Object>['options', i]) ?? '';
      if (text.isNotEmpty) options.add((value: text, label: text));
    }
  }
  return options;
}

/// Casa um valor inicial com uma opção por value ou label, sem
/// diferenciar maiúsculas: telas/rotas antigas mandavam o nome
/// ("Professor", "Ativo", "html") onde hoje vai o código.
String? _matchSelectOption(List<_SelectOption> options, String raw) {
  final text = raw.trim().toLowerCase();
  if (text.isEmpty) return null;
  for (final option in options) {
    if (option.value.toLowerCase() == text ||
        option.label.toLowerCase() == text) {
      return option.value;
    }
  }
  return null;
}

/// Seletor fechado acessível: rótulo visível persistente com
/// "(obrigatório)" em texto, flag isRequired, erro associado ao
/// próprio campo (hint + validationResult) e registro no formulário
/// para a página validar e focar o campo no submit — o mesmo
/// contrato do campo de texto.
class _AccessibleSelectField extends StatefulWidget {
  const _AccessibleSelectField({
    required this.label,
    required this.hint,
    required this.helperText,
    required this.initialValue,
    required this.options,
    required this.required,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final String? hint;
  final String? helperText;
  final String initialValue;
  final List<_SelectOption> options;
  final bool required;
  final bool enabled;
  final ValueChanged<String>? onChanged;

  @override
  State<_AccessibleSelectField> createState() => _AccessibleSelectFieldState();
}

class _AccessibleSelectFieldState extends State<_AccessibleSelectField> {
  final FocusNode _focusNode = FocusNode();
  final GlobalKey<FormFieldState<String>> _fieldKey =
      GlobalKey<FormFieldState<String>>();
  AcessiliaFormRegistry? _registry;
  late final AcessiliaFormFieldRegistration _registration;
  String? _value;
  bool _errorVisible = false;

  @override
  void initState() {
    super.initState();
    _value = _matchSelectOption(widget.options, widget.initialValue);
    _registration = AcessiliaFormFieldRegistration(
      label: widget.label,
      focusNode: _focusNode,
      validate: _validate,
    );
    _registration.showError = () {
      if (mounted && !_errorVisible && _validate() != null) {
        setState(() => _errorVisible = true);
      }
    };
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
  void didUpdateWidget(_AccessibleSelectField oldWidget) {
    super.didUpdateWidget(oldWidget);
    _registration.label = widget.label;
    // Valor que chega depois (edição pré-preenchida) entra no campo,
    // sem atropelar uma escolha em andamento com o foco no campo.
    if (widget.initialValue != oldWidget.initialValue && !_focusNode.hasFocus) {
      final next = _matchSelectOption(widget.options, widget.initialValue);
      if (next != _value) {
        _value = next;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _fieldKey.currentState?.didChange(next);
        });
      }
    }
  }

  @override
  void dispose() {
    _registry?.unregister(_registration);
    _focusNode.dispose();
    super.dispose();
  }

  String? _validate() {
    if (_value == null || _value!.isEmpty) {
      return widget.required
          ? 'Selecione uma opção para o campo ${widget.label}.'
          : null;
    }
    if (_matchSelectOption(widget.options, _value!) == null) {
      return 'Escolha uma opção válida para o campo ${widget.label}.';
    }
    return null;
  }

  String? _formValidator(String? value) {
    final error = _validate();
    if (error != null && !_errorVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_errorVisible) {
          setState(() => _errorVisible = true);
        }
      });
    }
    return error;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final displayedError = _errorVisible ? _validate() : null;
    final hasError = displayedError != null;
    final noOptions = widget.options.isEmpty;
    // MergeSemantics: sem ele, hint/isRequired/invalid ficavam num
    // nó separado do botão do seletor e o erro não era associado
    // ao campo que a pessoa foca.
    return MergeSemantics(
      child: Semantics(
        isRequired: widget.required,
        hint: hasError ? displayedError : null,
        validationResult: hasError
            ? ui.SemanticsValidationResult.invalid
            : ui.SemanticsValidationResult.none,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: DropdownButtonFormField<String>(
            key: _fieldKey,
            initialValue: _value,
            focusNode: _focusNode,
            isExpanded: true,
            // Seta decorativa: o botão do seletor já se anuncia pelo
            // rótulo + valor; ícone solto seria nó sem nome.
            icon: const ExcludeSemantics(child: Icon(Icons.arrow_drop_down)),
            decoration: InputDecoration(
              labelText: widget.required
                  ? '${widget.label} (obrigatório)'
                  : widget.label,
              hintText: noOptions
                  ? 'Nenhuma opção disponível'
                  : (widget.hint ?? 'Selecione uma opção'),
              helperText: widget.helperText,
              helperMaxLines: 3,
              border: const OutlineInputBorder(),
              focusedBorder: OutlineInputBorder(
                borderSide: BorderSide(color: scheme.primary, width: 3),
              ),
              filled: true,
              fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
            ),
            items: <DropdownMenuItem<String>>[
              for (final option in widget.options)
                DropdownMenuItem<String>(
                  value: option.value,
                  child: Text(option.label),
                ),
            ],
            onChanged: widget.enabled && !noOptions
                ? (next) {
                    setState(() {
                      _value = next;
                      _errorVisible = true;
                    });
                    widget.onChanged?.call(next ?? '');
                  }
                : null,
            validator: _formValidator,
            // Erro visual fora da semântica (como no campo de
            // texto): o erro é anunciado uma vez, como hint do
            // próprio campo, associado a ele.
            errorBuilder: (context, errorText) => ExcludeSemantics(
              child: Text(
                errorText,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: scheme.error),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Seletor múltiplo fechado: uma caixa de seleção por opção, cada
/// uma com nome e estado marcado próprios. O grupo tem rótulo
/// visível e o resumo do que está marcado em texto.
class _AccessibleMultiSelectField extends StatefulWidget {
  const _AccessibleMultiSelectField({
    required this.label,
    required this.helperText,
    required this.initialValue,
    required this.options,
    required this.required,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final String? helperText;
  final String initialValue;
  final List<_SelectOption> options;
  final bool required;
  final bool enabled;
  final ValueChanged<String>? onChanged;

  @override
  State<_AccessibleMultiSelectField> createState() =>
      _AccessibleMultiSelectFieldState();
}

class _AccessibleMultiSelectFieldState
    extends State<_AccessibleMultiSelectField> {
  // Nós externos estáveis por opção: o AcessiliaFocusLinkedControl
  // de cada caixa religa o foco neles, e o estado usa hasFocus para
  // não atropelar a seleção com valor inicial novo durante a edição.
  List<FocusNode> _optionFocusNodes = <FocusNode>[];

  /// Foco do GRUPO (fieldset): no submit com erro, o foco pousa
  /// aqui e o leitor anuncia rótulo do grupo + obrigatório +
  /// erro + inválido num nó só; o Tab seguinte é a primeira
  /// caixa. Fora da ordem de Tab (skipTraversal): é destino do
  /// erro e parada do leitor, não parada extra de teclado.
  final FocusNode _groupFocusNode = FocusNode(debugLabel: 'grupo-multi');
  bool _groupFocused = false;
  AcessiliaFormRegistry? _registry;
  late final AcessiliaFormFieldRegistration _registration;
  late Set<String> _selected;
  bool _errorVisible = false;

  Set<String> _parseInitial(String raw) {
    final selected = <String>{};
    for (final token in raw.split(',')) {
      final match = _matchSelectOption(widget.options, token);
      if (match != null) selected.add(match);
    }
    return selected;
  }

  @override
  void initState() {
    super.initState();
    _selected = _parseInitial(widget.initialValue);
    _registration = AcessiliaFormFieldRegistration(
      label: widget.label,
      focusNode: _groupFocusNode,
      validate: _validate,
    );
    // O grupo não é FormField: sem isto o erro obrigatório não
    // aparecia no submit (só depois de marcar/desmarcar).
    _registration.showError = () {
      if (mounted && !_errorVisible && _validate() != null) {
        setState(() => _errorVisible = true);
      }
    };
    _groupFocusNode.addListener(_syncGroupFocused);
    _optionFocusNodes = <FocusNode>[
      for (var i = 0; i < widget.options.length; i++) FocusNode(),
    ];
  }

  void _syncGroupFocused() {
    if (!mounted || _groupFocused == _groupFocusNode.hasFocus) return;
    setState(() => _groupFocused = _groupFocusNode.hasFocus);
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
  void didUpdateWidget(_AccessibleMultiSelectField oldWidget) {
    super.didUpdateWidget(oldWidget);
    _registration.label = widget.label;
    // Opções que chegam depois (dados da rota): nós de foco na
    // mesma quantidade, sem descartar os existentes/focados.
    while (_optionFocusNodes.length < widget.options.length) {
      _optionFocusNodes.add(FocusNode());
    }
    if (widget.initialValue != oldWidget.initialValue &&
        !_optionFocusNodes.any((node) => node.hasFocus)) {
      _selected = _parseInitial(widget.initialValue);
    }
  }

  @override
  void dispose() {
    _registry?.unregister(_registration);
    _groupFocusNode.removeListener(_syncGroupFocused);
    _groupFocusNode.dispose();
    for (final node in _optionFocusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  String? _validate() {
    if (widget.required && _selected.isEmpty) {
      return 'Selecione pelo menos uma opção para o campo '
          '${widget.label}.';
    }
    return null;
  }

  void _toggle(_SelectOption option, bool? checked) {
    setState(() {
      if (checked ?? false) {
        _selected.add(option.value);
      } else {
        _selected.remove(option.value);
      }
      _errorVisible = true;
    });
    // Ordem das opções da tela, não a ordem em que foram marcadas.
    final ordered = <String>[
      for (final o in widget.options)
        if (_selected.contains(o.value)) o.value,
    ];
    widget.onChanged?.call(ordered.join(', '));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final displayedError = _errorVisible ? _validate() : null;
    final selectedLabels = <String>[
      for (final option in widget.options)
        if (_selected.contains(option.value)) option.label,
    ];
    return Semantics(
      // Nó do grupo nomeado: é nele que required/invalid/erro
      // moram, associados ao conjunto de caixas.
      container: true,
      label: widget.required ? '${widget.label} (obrigatório)' : widget.label,
      isRequired: widget.required,
      hint: displayedError,
      validationResult: displayedError != null
          ? ui.SemanticsValidationResult.invalid
          : ui.SemanticsValidationResult.none,
      // Grupo focável (fieldset): destino do foco no erro e
      // parada do leitor com nome/estado; teclado pula (o Focus
      // abaixo é skipTraversal) e vai direto às caixas.
      focusable: true,
      focused: _groupFocused,
      onFocus: _groupFocusNode.requestFocus,
      explicitChildNodes: true,
      child: Focus(
        focusNode: _groupFocusNode,
        skipTraversal: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            // Rótulo visível fora da semântica: o nó do grupo já
            // anuncia o mesmo texto (com required/invalid/erro);
            // os dois juntos seriam leitura duplicada.
            ExcludeSemantics(
              child: Text(
                widget.required
                    ? '${widget.label} (obrigatório)'
                    : widget.label,
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            if (widget.helperText != null) ...<Widget>[
              const SizedBox(height: 4),
              Text(widget.helperText!),
            ],
            if (widget.options.isEmpty) ...<Widget>[
              const SizedBox(height: 8),
              const Text('Nenhuma opção disponível.'),
            ],
            for (var i = 0; i < widget.options.length; i++)
              // Um nó por caixa (nome + marcado + toque), como no
              // AccessibleSwitchTile: o CheckboxListTile sozinho
              // deixa dois nós, o tile rotulado e a caixa sem nome.
              // Foco religado pelo mesmo controle (checked, sem
              // papel de botão): Tab pousa e o leitor anuncia nome
              // + marcado, em vez de silêncio.
              AcessiliaFocusLinkedControl(
                label: widget.options[i].label,
                hint: null,
                headingLevel: null,
                enabled: widget.enabled,
                liveRegion: false,
                selected: null,
                isButton: false,
                checked: _selected.contains(widget.options[i].value),
                focusNode: _optionFocusNodes[i],
                onTap: widget.enabled
                    ? () => _toggle(
                        widget.options[i],
                        !_selected.contains(widget.options[i].value),
                      )
                    : null,
                buildControl: (focusNode) => ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: CheckboxListTile(
                    focusNode: focusNode,
                    title: Text(widget.options[i].label),
                    value: _selected.contains(widget.options[i].value),
                    onChanged: widget.enabled
                        ? (checked) => _toggle(widget.options[i], checked)
                        : null,
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    dense: false,
                    overlayColor: WidgetStateProperty.resolveWith<Color?>((
                      states,
                    ) {
                      if (states.contains(WidgetState.focused)) {
                        return scheme.primary.withValues(alpha: 0.22);
                      }
                      return null;
                    }),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 4),
            // Resumo visual do que está marcado (não só as caixas).
            // Fora da semântica: cada caixa já anuncia nome + estado
            // marcado, e o resumo repetiria grupo e opções na
            // leitura do leitor de tela.
            ExcludeSemantics(
              child: Text(
                selectedLabels.isEmpty
                    ? 'Nenhuma opção selecionada em ${widget.label}.'
                    : 'Selecionado em ${widget.label}: '
                          '${selectedLabels.join(', ')}.',
              ),
            ),
            if (displayedError != null) ...<Widget>[
              const SizedBox(height: 4),
              ExcludeSemantics(
                child: Text(
                  displayedError,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: scheme.error),
                ),
              ),
            ],
          ],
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

/// Data digitada/exibida: dia/mês/ano (aceita também ISO, que é como
/// algumas rotas mandam o valor inicial). Data inexistente
/// (31/02/2026) é inválida: o DateTime cru rolaria para março.
DateTime? _parseDateValue(String raw) {
  final text = raw.trim();
  final br = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(text);
  final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(text);
  final int day, month, year;
  if (br != null) {
    day = int.parse(br.group(1)!);
    month = int.parse(br.group(2)!);
    year = int.parse(br.group(3)!);
  } else if (iso != null) {
    year = int.parse(iso.group(1)!);
    month = int.parse(iso.group(2)!);
    day = int.parse(iso.group(3)!);
  } else {
    return null;
  }
  final date = DateTime(year, month, day);
  if (date.year != year || date.month != month || date.day != day) {
    return null;
  }
  return date;
}

String _formatDateValue(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}/${date.year}';

/// Valor inicial de data para exibição: ISO vira dia/mês/ano; o que
/// não é data fica como veio (a validação aponta o erro).
String _displayDate(String raw) {
  final parsed = _parseDateValue(raw);
  return parsed == null ? raw : _formatDateValue(parsed);
}

bool _looksLikeUrl(String text) {
  final uri = Uri.tryParse(text.trim());
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}
