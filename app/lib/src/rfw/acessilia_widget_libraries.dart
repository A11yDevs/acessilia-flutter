part of 'acessilia_local_widgets.dart';

// Bibliotecas de widgets locais core/material e estilo de cabeçalho.
// Etapa 12: extraído de acessilia_local_widgets.dart sem mudar
// comportamento (mesma biblioteca via part).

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
