part of 'acessilia_local_widgets.dart';

// Campo de texto acessível.
// Etapa 12: extraído de acessilia_local_widgets.dart sem mudar
// comportamento (mesma biblioteca via part).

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
    } else if (_isEmail && text.isNotEmpty && !looksLikeEmail(text)) {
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
