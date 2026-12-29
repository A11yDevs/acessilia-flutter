part of 'acessilia_local_widgets.dart';

// Biblioteca de widgets de formulário.
// Etapa 12: extraído de acessilia_local_widgets.dart sem mudar
// comportamento (mesma biblioteca via part).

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
