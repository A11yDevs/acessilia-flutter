part of 'acessilia_local_widgets.dart';

// Campos de seleção acessíveis (simples e múltipla).
// Etapa 12: extraído de acessilia_local_widgets.dart sem mudar
// comportamento (mesma biblioteca via part).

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
