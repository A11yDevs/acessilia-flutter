part of 'rfw_screen_page.dart';

// Validação e envio de formulário.
// Etapa 12: métodos extraídos de _RfwScreenPageState sem mudar
// comportamento (extension na mesma biblioteca via part; campos,
// initState/dispose e build continuam na classe).

extension _RfwScreenSubmit on _RfwScreenPageState {
  /// Valida o formulário antes de qualquer envio. Erro fica associado ao
  /// campo (errorText), o resumo é anunciado e o foco vai para o primeiro
  /// campo inválido.
  bool _validateFormBeforeSubmit() {
    if (!_formRegistry.hasFields) return true;
    final formState = _formKey.currentState;
    var invalid = _formRegistry.invalidFields;
    // Período com término antes do início: cada data sozinha é
    // válida, o conjunto não. O erro mora NO campo de término
    // (hint + inválido + texto visível, como aria-describedby),
    // não só numa mensagem solta: ao focar o término, o leitor
    // anuncia rótulo + erro associados.
    final startDate = _parseFormDate('${_formValues['startDate'] ?? ''}');
    final endDate = _parseFormDate('${_formValues['endDate'] ?? ''}');
    if (startDate != null && endDate != null && endDate.isBefore(startDate)) {
      _formRegistry
          .fieldContaining('término')
          ?.setExternalError
          ?.call(
            'A data de término é anterior à data de início. '
            'Corrija a data de término.',
          );
      invalid = _formRegistry.invalidFields;
    }
    if (invalid.isEmpty) {
      formState?.validate();
      return true;
    }
    _setState(() => _formAttempted = true);
    // Mostra os erros junto de cada campo — inclusive os que
    // não são FormField (grupo de caixas obrigatório).
    for (final entry in invalid) {
      entry.field.showError?.call();
    }
    formState?.validate();
    final first = invalid.first;
    // Resumo visível (SnackBar) sem repetir o erro do campo, que
    // já está associado a ele: repetir anunciaria duas vezes.
    final summary = invalid.length == 1
        ? 'Há 1 campo com erro. Corrija o campo ${first.field.label}.'
        : 'Há ${invalid.length} campos com erro. '
              'Comece pelo campo ${first.field.label}.';
    _showMessage(summary, assertive: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) first.field.focusNode.requestFocus();
    });
    return false;
  }

  /// Enter no campo de senha (ou submitOnEnter) pede o envio à página.
  void _submitRequestedFromField() {
    if (widget.screenId == 'login') {
      _submitForm('/api/v1/actions/login');
    }
  }

  void _setSubmitting(bool value, {String? busyKey}) {
    _isSubmitting = value;
    _submittingBusyKey = value ? busyKey : null;
    // Espelha nos dados da tela: o botão de submit (isLoading:
    // data.isSubmitting) desabilita e anuncia no próprio botão.
    // Qual botão é o dele vem do busyKey no AcessiliaBusyScope.
    _data.update('isSubmitting', value);
    if (mounted) _setState(() {});
  }

  void _setGeneratingAudio(bool value, {String? busyKey}) {
    _isGeneratingAudio = value;
    _generatingBusyKey = value ? busyKey : null;
    _data.update('isGeneratingAudio', value);
    if (mounted) _setState(() {});
  }

  void _setAudioControlBusy(bool value) {
    if (mounted) _setState(() => _audioControlBusy = value);
  }

  void _setDownloading(bool value, {String? busyKey}) {
    _isDownloading = value;
    _downloadingBusyKey = value ? busyKey : null;
    _data.update('isDownloading', value);
    if (mounted) _setState(() {});
  }

  /// Envio concluído com sucesso: o que está no formulário vira o
  /// novo ponto limpo (F5 depois de salvar não pede confirmação
  /// para descartar o que já foi salvo).
  void _markFormSaved() {
    _initialFormValues = Map<String, Object>.from(_formValues);
  }

  /// Foco pós-erro de login, depois do frame (o SnackBar entrando
  /// não rouba o foco): e-mail inválido/vazio volta ao e-mail;
  /// senha errada/vazia vai ao campo de senha.
  void _focusLoginField({required bool email}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (email) {
        _formRegistry.focusEmailField();
      } else {
        _formRegistry.focusPasswordField();
      }
    });
  }

  Future<void> _submitForm(String endpoint, [DynamicMap? arguments]) async {
    if (_isSubmitting) {
      _announce('Um envio já está em andamento. Aguarde.');
      return;
    }
    if (endpoint == '/api/v1/auth/logout' ||
        endpoint == '/api/v1/actions/logout') {
      await _handleLogout();
      return;
    }
    // Remover função de um usuário é destrutivo: confirmar antes de
    // enviar, com Cancelar focado (Enter acidental não remove).
    if (Uri.tryParse(endpoint)?.path == '/api/v1/admin/user-roles/remove') {
      final confirmed = await _confirmRoleRemoval(
        userName: arguments?['userName'] as String?,
        roleLabel: arguments?['roleLabel'] as String?,
      );
      if (!confirmed || !mounted) return;
    }
    // Nenhum envio sai com campo inválido: erro no campo, anúncio do
    // resumo e foco no primeiro campo com erro. Exceções: botões de
    // status da fila e iniciar revisão não são o formulário da tela
    // (a justificativa vazia da conclusão não pode bloquear iniciar
    // outra revisão). Concluir valida: justificativa é obrigatória.
    final isRequestStatus =
        Uri.tryParse(endpoint)?.path == '/api/v1/solicitacoes/status';
    ReviewSubmitAction? reviewAction;
    try {
      reviewAction = RfwRepository.tryParseReviewEndpoint(endpoint);
    } on ArgumentError {
      _showMessage(
        'Este envio não é permitido pelo aplicativo.',
        assertive: true,
        focusContent: true,
      );
      return;
    }
    // Encerrar revisão superada também ignora o formulário: não
    // decide o conteúdo e a justificativa (de outra revisão em
    // andamento, se houver campo na tela) não pode bloquear nem
    // acompanhar o encerramento.
    final closesSuperseded =
        reviewAction is ConcludeReviewAction &&
        reviewAction.conclusion == ReviewConclusion.superada;
    final bypassesForm =
        isRequestStatus ||
        reviewAction is StartReviewAction ||
        closesSuperseded;
    if (!bypassesForm && !_validateFormBeforeSubmit()) return;
    // Concluir revisão é decisão com efeito imediato (publica,
    // reprova ou devolve para correção) e o campo de justificativa
    // é único para todas as revisões em andamento: confirmar
    // nomeando material, decisão e justificativa antes de enviar,
    // para a justificativa não ir para o material errado.
    if (reviewAction is ConcludeReviewAction) {
      final notes = closesSuperseded
          ? ''
          : ((_formValues['reviewNotes'] as String?) ?? '').trim();
      if (notes.isEmpty && !closesSuperseded) {
        _showMessage(
          'Informe a justificativa para aprovar, reprovar ou '
          'solicitar correção.',
          assertive: true,
          focusContent: true,
        );
        return;
      }
      final confirmed = await _confirmReviewConclusion(
        action: reviewAction,
        materialTitle: arguments?['materialTitle'] as String?,
        decisionLabel: arguments?['decisionLabel'] as String?,
        notes: notes,
      );
      if (!confirmed || !mounted) return;
    }
    _setSubmitting(true, busyKey: arguments?['busyKey'] as String?);

    final api = widget.apiService;
    if (api != null && reviewAction != null) {
      await _submitReview(api, reviewAction);
      _setSubmitting(false);
      return;
    }

    // Rotas com resposta tipada são tratadas pelo ApiService.
    if (api != null) {
      switch (endpoint) {
        case '/api/v1/usuarios/preferencias':
          await _submitPreferences(api);
          _setSubmitting(false);
          return;
        case '/api/v1/accessibility-requests':
          await _submitAccessibilityRequest(api, arguments);
          _setSubmitting(false);
          return;
        case '/api/v1/admin/backups':
          await _submitBackup(api, arguments);
          _setSubmitting(false);
          return;
        case '/api/v1/admin/system-config':
          await _submitSystemConfig(api, arguments);
          _setSubmitting(false);
          return;
      }
    }

    if (endpoint == '/api/v1/actions/login') {
      // Fluxo SDUI: submissão do formulário de login via ApiService.
      final email = ((_formValues['email'] as String?) ?? '').trim();
      final password = (_formValues['password'] as String?) ?? '';
      // Validação no cliente, com mensagem clara e anunciada, antes de
      // qualquer chamada ao servidor.
      if (email.isEmpty || password.isEmpty) {
        _showMessage(
          'Informe seu e-mail e sua senha para entrar.',
          assertive: true,
        );
        _focusLoginField(email: email.isEmpty);
        _setSubmitting(false);
        return;
      }
      if (!looksLikeEmail(email)) {
        _showMessage(
          'Informe um e-mail válido, por exemplo nome@instituicao.br.',
          assertive: true,
        );
        _focusLoginField(email: true);
        _setSubmitting(false);
        return;
      }
      try {
        final result = await widget.apiService!.login(email, password);
        if (mounted) {
          if (result.ok) {
            _showMessage('Autenticação bem-sucedida.');
            // Navega para o dashboard autenticado com dados do usuário.
            _formValues.clear();
            await _navigateToDashboard(
              userName: result.userName ?? email.split('@').first,
              role: result.role,
            );
          } else {
            _showMessage(
              result.message ??
                  'E-mail ou senha incorretos. Confira e tente novamente.',
              assertive: true,
            );
            // Senha errada: foco direto no campo de senha (por tipo,
            // não pelo texto do rótulo), não no conteúdo da tela.
            _focusLoginField(email: false);
          }
        }
        _setSubmitting(false);
        return;
      } catch (error) {
        if (mounted) {
          // Credencial recusada é o caminho real de erro (o servidor
          // responde 401/403/423, não 200 com ok:false): mensagem
          // assertiva E foco de volta ao campo de senha, para corrigir
          // e tentar de novo sem recomeçar a navegação do topo da tela.
          _showMessage(
            _friendlyError(error, 'entrar na sua conta'),
            assertive: true,
          );
          _focusLoginField(email: false);
        }
        _setSubmitting(false);
        return;
      }
    }

    // Troca de senha (etapa 11): só os três campos de senha vão
    // para o servidor — nunca o formulário inteiro de preferências
    // junto — e os campos são limpos ao fim da tentativa, dê certo
    // ou não, para a senha não ficar morando no estado da tela.
    if (endpoint == '/api/v1/auth/change-password') {
      final current = (_formValues['currentPassword'] as String?) ?? '';
      final next = (_formValues['newPassword'] as String?) ?? '';
      final confirm = (_formValues['confirmPassword'] as String?) ?? '';
      void clearPasswordFields() {
        for (final key in const [
          'currentPassword',
          'newPassword',
          'confirmPassword',
        ]) {
          _formValues[key] = '';
          _initialFormValues[key] = '';
        }
        _data.update('form', Map<String, Object>.from(_formValues));
      }

      if (current.isEmpty || next.isEmpty || confirm.isEmpty) {
        _showMessage(
          'Informe a senha atual, a nova senha e a confirmação.',
          assertive: true,
        );
        _setSubmitting(false);
        return;
      }
      if (next != confirm) {
        _showMessage(
          'A confirmação não é igual à nova senha. '
          'Confira e tente de novo.',
          assertive: true,
        );
        _setSubmitting(false);
        return;
      }
      try {
        final message = await widget.repository.submitForm(endpoint, {
          'currentPassword': current,
          'newPassword': next,
          'confirmPassword': confirm,
        });
        if (mounted) {
          _markFormSaved();
          _showMessage(message, focusContent: true);
        }
      } catch (error) {
        if (mounted) {
          final message = error is RfwSubmitException
              ? error.message
              : error is ArgumentError
              ? 'Este envio não é permitido pelo aplicativo.'
              : _friendlyError(error, 'alterar a senha');
          _showMessage(message, assertive: true, focusContent: true);
        }
      } finally {
        clearPasswordFields();
        _setSubmitting(false);
      }
      return;
    }

    try {
      final message = await widget.repository.submitForm(endpoint, _formValues);
      if ((isRequestStatus || reviewAction != null) && mounted) {
        // Fila recarregada já com o novo estado antes do anúncio.
        await _loadScreen(isRefresh: true);
      }
      if (mounted) {
        _markFormSaved();
        _showMessage(message, focusContent: true);
      }
    } catch (error) {
      if (mounted) {
        final message = error is RfwSubmitException
            ? error.message
            : error is ArgumentError
            ? 'Este envio não é permitido pelo aplicativo.'
            : _friendlyError(error, 'enviar os dados');
        _showMessage(message, assertive: true, focusContent: true);
      }
    } finally {
      _setSubmitting(false);
    }
  }
}
