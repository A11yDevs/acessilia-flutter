part of 'rfw_screen_page.dart';

// Envios específicos: revisão, preferências, solicitação, backup e config.
// Etapa 12: métodos extraídos de _RfwScreenPageState sem mudar
// comportamento (extension na mesma biblioteca via part; campos,
// initState/dispose e build continuam na classe).

extension _RfwScreenSubmitActions on _RfwScreenPageState {
  /// Confirmação da remoção de função: nomeia a função E o usuário
  /// (dos argumentos do botão da tela; tela em cache antiga, sem
  /// eles, cai no texto genérico), título como cabeçalho, efeito
  /// explicado em texto e Cancelar como ação focada ao abrir.
  Future<bool> _confirmRoleRemoval({
    String? userName,
    String? roleLabel,
  }) async {
    final user = (userName == null || userName.trim().isEmpty)
        ? 'este usuário'
        : userName.trim();
    final role = (roleLabel == null || roleLabel.trim().isEmpty)
        ? 'a função'
        : 'a função ${roleLabel.trim()}';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Semantics(
          header: true,
          headingLevel: 2,
          child: Text('Remover $role de $user?'),
        ),
        content: Text(
          'Você vai remover $role de $user. $user perderá o acesso '
          'correspondente a essa função. Você poderá adicionar a '
          'função de novo depois, se necessário.',
        ),
        actions: <Widget>[
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('Remover $role de $user'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  /// Confirmação da conclusão de revisão: nomeia material, decisão
  /// e justificativa, explica o efeito e abre com Cancelar focado
  /// (Enter acidental não conclui). Título/decisão vêm dos
  /// argumentos do botão da tela; sem eles (tela em cache antiga),
  /// a decisão sai do endpoint já validado.
  Future<bool> _confirmReviewConclusion({
    required ConcludeReviewAction action,
    required String? materialTitle,
    required String? decisionLabel,
    required String notes,
  }) async {
    final superseded = action.conclusion == ReviewConclusion.superada;
    final decision = (decisionLabel == null || decisionLabel.trim().isEmpty)
        ? switch (action.conclusion) {
            ReviewConclusion.aprovado => 'aprovar e publicar',
            ReviewConclusion.reprovado => 'reprovar',
            ReviewConclusion.correcaoSolicitada => 'solicitar correção de',
            ReviewConclusion.superada => 'encerrar como superada a revisão de',
          }
        : decisionLabel.trim();
    final material = (materialTitle == null || materialTitle.trim().isEmpty)
        ? 'este material'
        : '"${materialTitle.trim()}"';
    final consequence = switch (action.conclusion) {
      ReviewConclusion.aprovado => 'O material será publicado.',
      ReviewConclusion.reprovado =>
        'O material ficará reprovado e não será publicado.',
      ReviewConclusion.correcaoSolicitada =>
        'O material voltará para correção e não será publicado.',
      ReviewConclusion.superada =>
        'O material foi reprocessado durante a revisão: ele não '
            'será publicado nem reprovado e a versão nova voltará '
            'à fila, como processada, para ser revisada.',
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Semantics(
          header: true,
          headingLevel: 2,
          child: Text(
            superseded ? 'Encerrar revisão superada?' : 'Concluir revisão?',
          ),
        ),
        content: Text(
          'Você vai $decision $material.\n\n'
          '${superseded ? '' : 'Justificativa: "$notes"\n\n'}'
          '$consequence'
          '${superseded ? '' : ' Confira se a justificativa é deste material antes de confirmar.'}',
        ),
        actions: <Widget>[
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              superseded ? 'Encerrar revisão superada' : 'Confirmar conclusão',
            ),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  /// Iniciar/concluir revisão pelo cliente tipado. O alvo/decisão
  /// vêm da ação já validada contra a allowlist estrita; do
  /// formulário só sai a justificativa. Depois, a tela recarrega
  /// (fila -> em andamento -> histórico) antes do anúncio.
  Future<void> _submitReview(ApiService api, ReviewSubmitAction action) async {
    try {
      final review = switch (action) {
        StartReviewAction(:final materialVersionId) => await api.startReview(
          materialVersionId: materialVersionId,
        ),
        ConcludeReviewAction(:final reviewId, :final conclusion) =>
          await api.concludeReview(
            reviewId: reviewId,
            status: switch (conclusion) {
              ReviewConclusion.aprovado => ReviewConclusionStatus.aprovado,
              ReviewConclusion.reprovado => ReviewConclusionStatus.reprovado,
              ReviewConclusion.correcaoSolicitada =>
                ReviewConclusionStatus.correcaoSolicitada,
              ReviewConclusion.superada => ReviewConclusionStatus.superada,
            },
            notes: conclusion == ReviewConclusion.superada
                ? ''
                : ((_formValues['reviewNotes'] as String?) ?? '').trim(),
          ),
      };
      if (mounted) {
        await _loadScreen(isRefresh: true);
      }
      if (mounted) {
        _markFormSaved();
        _showMessage(
          review.message ??
              (action is StartReviewAction
                  ? 'Revisão iniciada. O material está em revisão.'
                  : 'Revisão concluída.'),
          focusContent: true,
        );
      }
    } catch (error) {
      if (mounted) {
        _showMessage(
          error is ArgumentError
              ? 'Informe a justificativa para aprovar, reprovar ou '
                    'solicitar correção.'
              : _friendlyError(
                  error,
                  action is StartReviewAction
                      ? 'iniciar a revisão'
                      : 'concluir a revisão',
                ),
          assertive: true,
          focusContent: true,
        );
      }
    }
  }

  Future<void> _submitPreferences(ApiService api) async {
    // O interruptor da tela emite fieldChanged {key: "highContrast",
    // value: bool}; o contrato da API é contrastMode 'high'/'normal'.
    // Derivar do interruptor (ou do estado já aplicado) em vez de ler
    // um 'contrastMode' que a tela nunca emite — era por isso que o
    // alto contraste sempre salvava como 'normal'.
    final highContrast = _formValues['highContrast'];
    final contrastMode = highContrast is bool
        ? (highContrast ? 'high' : 'normal')
        : (_formValues['contrastMode'] as String?) ?? _preferences.contrastMode;
    final dyslexia =
        (_formValues['dyslexiaFont'] as bool?) ?? _preferences.dyslexiaFont;
    final fontSize =
        (_formValues['fontSize'] as num?)?.toInt() ??
        _preferences.fontSize.toInt();
    final format =
        (_formValues['preferredDownloadFormat'] as String?) ??
        _preferences.preferredDownloadFormat;
    // A régua de leitura também é preferência persistida: vai no
    // submit (antes era descartada e voltava desligada ao reabrir).
    final readingRuler =
        (_formValues['readingRuler'] as bool?) ?? _preferences.readingRuler;
    try {
      await api.savePreferences(
        'current',
        ApiAccessibilityPreferences(
          contrastMode: contrastMode,
          fontSize: fontSize,
          dyslexiaFont: dyslexia,
          readingRuler: readingRuler,
          preferredDownloadFormat: format,
        ),
      );
      if (mounted) {
        _markFormSaved();
        _showMessage('Preferências salvas com sucesso.', focusContent: true);
      }
    } catch (error) {
      if (mounted) {
        _showMessage(
          _friendlyError(error, 'salvar as preferências'),
          assertive: true,
          focusContent: true,
        );
      }
    }
  }

  Future<void> _submitAccessibilityRequest(
    ApiService api,
    DynamicMap? arguments,
  ) async {
    final materialId =
        (arguments?['materialId'] as String?) ??
        (_formValues['materialId'] as String?) ??
        '';
    final requestType =
        (arguments?['requestType'] as String?) ??
        (_formValues['type'] as String?) ??
        '';
    final description =
        (arguments?['description'] as String?) ??
        (_formValues['description'] as String?) ??
        '';
    if (materialId.isEmpty || requestType.isEmpty || description.isEmpty) {
      if (mounted) {
        _showMessage(
          'Preencha todos os campos da solicitação.',
          assertive: true,
        );
        // Foco no primeiro campo vazio que existir na tela.
        if (!_formRegistry.focusFieldContaining('descri')) {
          _formRegistry.focusFieldContaining('tipo');
        }
      }
      return;
    }
    try {
      final result = await api.createAccessibilityRequest(
        materialId: materialId,
        requestType: requestType,
        description: description,
      );
      if (mounted) {
        if (result.success) _markFormSaved();
        _showMessage(
          result.success
              ? 'Solicitação de acessibilidade submetida.'
              : result.message,
          assertive: !result.success,
          focusContent: true,
        );
      }
    } catch (error) {
      if (mounted) {
        _showMessage(
          _friendlyError(error, 'enviar a solicitação'),
          assertive: true,
          focusContent: true,
        );
      }
    }
  }

  Future<void> _submitBackup(ApiService api, DynamicMap? arguments) async {
    final type = (arguments?['type'] as String?) ?? 'manual';
    final description = (arguments?['description'] as String?) ?? '';
    try {
      final result = await api.createBackup(
        type: type,
        description: description.isEmpty ? null : description,
      );
      if (mounted) {
        if (result.success) _markFormSaved();
        _showMessage(
          result.success ? 'Backup criado com sucesso.' : result.message,
          assertive: !result.success,
          focusContent: true,
        );
      }
    } catch (error) {
      if (mounted) {
        _showMessage(
          _friendlyError(error, 'criar o backup'),
          assertive: true,
          focusContent: true,
        );
      }
    }
  }

  Future<void> _submitSystemConfig(
    ApiService api,
    DynamicMap? arguments,
  ) async {
    final config = <String, dynamic>{};
    if (arguments != null) {
      for (final entry in arguments.entries) {
        if (entry.key != 'endpoint') {
          config[entry.key.toString()] = entry.value;
        }
      }
    }
    if (config.isEmpty) {
      for (final entry in _formValues.entries) {
        config[entry.key] = entry.value;
      }
    }
    try {
      final result = await api.updateSystemConfig(config);
      if (mounted) {
        if (result.success) _markFormSaved();
        _showMessage(
          result.success
              ? 'Configuração atualizada com sucesso.'
              : 'Falha ao atualizar configuração.',
          assertive: !result.success,
          focusContent: true,
        );
      }
    } catch (error) {
      if (mounted) {
        _showMessage(
          _friendlyError(error, 'atualizar a configuração'),
          assertive: true,
          focusContent: true,
        );
      }
    }
  }

  /// Pós-login: o painel vira a RAIZ da pilha. Antes era só
  /// `pushReplacement` do login, e a home de boas-vindas anônima
  /// continuava embaixo: um "voltar" (Alt+Seta, Esc ou botão voltar)
  /// no painel caía de novo no texto de boas-vindas + "Entrar na
  /// sua conta", como se o login não tivesse acontecido. Sair e
  /// voltar ao início continuam existindo como ações explícitas
  /// do próprio painel.
  ///
  /// O servidor identifica a pessoa pelo Bearer da sessão. Nome e
  /// perfil não vão na URL: ela aparece nos logs do servidor e de
  /// qualquer proxy no caminho.
  Future<void> _navigateToDashboard() async {
    await Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (_) => RfwScreenPage(
          screenId: 'dashboard',
          repository: widget.repository,
          apiService: widget.apiService,
          preferences: _preferences,
          onPreferencesChanged: _applyPreferences,
        ),
      ),
      (route) => false,
    );
  }

  /// Aplica uma mudança de preferência em tempo real e repassa ao app.
  void _applyPreferences(AccessibilityPreferences next) {
    // A tela intermediária pode já ter sido descartada (ex.: home
    // removida da pilha no pós-login): mesmo assim a mudança precisa
    // chegar ao app, senão contraste/fonte não aplicam e o setState
    // em State descartado lança exceção a cada switch.
    if (mounted && next != _preferences) {
      _setState(() => _preferences = next);
    }
    widget.onPreferencesChanged?.call(next);
  }
}
