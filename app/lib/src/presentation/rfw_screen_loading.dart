part of 'rfw_screen_page.dart';

// Carregamento da tela, polling de processamento e mensagens.
// Etapa 12: métodos extraídos de _RfwScreenPageState sem mudar
// comportamento (extension na mesma biblioteca via part; campos,
// initState/dispose e build continuam na classe).

extension _RfwScreenLoading on _RfwScreenPageState {
  /// Status por id nos dados da tela (lista: metaLabel; detalhe:
  /// statusMessage), para distinguir conclusão de falha.
  Map<String, String> _statusByIdIn(Map<String, Object> data) {
    final byId = <String, String>{};
    final items = data['items'];
    if (items is List) {
      for (final item in items) {
        if (item is Map) {
          byId['${item['id'] ?? ''}'] = '${item['metaLabel'] ?? ''}';
        }
      }
    }
    final message = '${data['statusMessage'] ?? ''}';
    if (message.isNotEmpty) {
      // Detalhe pronto: Ouvir liberado marca o desfecho de sucesso;
      // statusMessage sozinha é genérica demais para anunciar.
      byId['detalhe'] = data['listenState'] == 'ready'
          ? 'Processado $message'
          : message;
    }
    return byId;
  }

  bool _isProcessingLabel(String label) =>
      label.contains('Processando') ||
      label.contains('Aguardando processamento') ||
      label.contains('Status: Enviado') ||
      label.contains('ainda está sendo processado');

  void _scheduleProcessingRefresh() {
    _processingRefreshTimer?.cancel();
    if (_processingIds.isEmpty) return;
    if (widget.screenId != 'materials' &&
        widget.screenId != 'material_detail') {
      return;
    }
    // Teto com backoff: material travado não gera fetch para sempre.
    if (_processingPollAttempts >= 36) {
      _announce(
        'O material continua em processamento. '
        'Atualize a tela para verificar novamente.',
      );
      return;
    }
    final seconds = _processingPollAttempts < 12
        ? 5
        : _processingPollAttempts < 24
        ? 15
        : 30;
    _processingRefreshTimer = Timer(Duration(seconds: seconds), () {
      if (!mounted) return;
      // Rota coberta (detalhe sobre a lista) não busca nem anuncia;
      // só reagenda para quando voltar a ser a tela atual.
      if (ModalRoute.of(context)?.isCurrent != true) {
        _scheduleProcessingRefresh();
        return;
      }
      _processingPollAttempts++;
      unawaited(_loadScreen(silent: true));
    });
  }

  Future<void> _loadScreen({
    bool isRefresh = false,
    bool silent = false,
  }) async {
    if (_loadInProgress) {
      // Polling não morre porque um load manual estava em andamento.
      if (silent) _scheduleProcessingRefresh();
      return;
    }
    _loadInProgress = true;
    if (mounted && !silent) {
      _setState(() {
        _isLoading = true;
        _error = null;
      });
    }

    try {
      final result = await widget.repository.fetchScreen(
        widget.screenId,
        queryParams: widget.queryParams,
      );
      if (!mounted) return;

      // Painel pedindo login mesmo com token salvo (resposta nova do
      // servidor, não cache/offline): a sessão expirou ou foi
      // revogada. Limpar o token morto para o app não abrir no
      // painel nem mostrar "Sair da conta" de uma sessão que o
      // servidor já não reconhece.
      if (widget.screenId == 'dashboard' &&
          !result.isFromCache &&
          !result.isOfflineFallback &&
          result.screen.initialData['state'] == 'error' &&
          result.screen.initialData['errorAction'] == 'login') {
        final prefs = await SharedPreferences.getInstance();
        final token = prefs.getString(ApiService.tokenPrefsKey);
        if (token != null && token.isNotEmpty) {
          await widget.repository.clearCachedScreensAndSession();
          if (!mounted) return;
        }
      }

      // Servidor responde 200 com payload de erro (sessão expirada
      // vira state:error/errorAction:login, não 401): no polling
      // silencioso isso NÃO pode trocar a tela em silêncio.
      if (silent && result.screen.initialData['state'] == 'error') {
        if (result.screen.initialData['errorAction'] == 'login') {
          _processingRefreshTimer?.cancel();
          _announce(
            'Sua sessão expirou. Entre novamente para '
            'acompanhar o processamento.',
          );
        } else {
          _scheduleProcessingRefresh();
        }
        return;
      }

      // Polling silencioso que cai em forbidden/not_found (permissão
      // revogada no meio): não trocar a tela em silêncio nem seguir
      // buscando — anunciar e parar, mantendo o que está na tela.
      if (silent &&
          (result.screen.screenId == 'forbidden' ||
              result.screen.screenId == 'not_found')) {
        _processingRefreshTimer?.cancel();
        _announce(
          'Você não tem mais acesso a esta tela. '
          'Volte e entre novamente se precisar.',
          assertive: true,
        );
        return;
      }

      // Refresh silencioso nunca serve cache/offline: status velho
      // fingindo atual é pior que manter o que já está na tela.
      if (silent && (result.isFromCache || result.isOfflineFallback)) {
        _scheduleProcessingRefresh();
        return;
      }

      final library = parseLibraryFile(result.screen.rfwtxt);
      _runtime.update(_RfwScreenPageState._mainName, library);

      _formValues.clear();
      for (final entry in result.screen.initialData.entries) {
        if (entry.key == 'form' && entry.value is Map) {
          final rawForm = entry.value as Map;
          for (final field in rawForm.entries) {
            if (field.value != null) {
              _formValues[field.key.toString()] = field.value as Object;
            }
          }
        }
      }
      _initialFormValues = Map<String, Object>.from(_formValues);
      // Estado de andamento do CLIENTE dentro dos dados da tela:
      // os botões de submit/TTS/download da tela remota leem
      // data.isSubmitting/isGeneratingAudio/isDownloading no
      // isLoading deles, então o botão que a pessoa apertou é quem
      // anuncia "carregando, aguarde" e fica desabilitado — não um
      // indicador solto longe do foco. O cliente vence o servidor:
      // é ele quem sabe se há envio/geração/download em curso.
      _data = DynamicContent(<String, Object>{
        ...result.screen.initialData,
        'isSubmitting': _isSubmitting,
        'isGeneratingAudio': _isGeneratingAudio,
        'isDownloading': _isDownloading,
      });
      _formAttempted = false;

      final previousProcessing = _processingIds;
      final statusById = _statusByIdIn(result.screen.initialData);
      _processingIds = <String>{
        for (final entry in statusById.entries)
          if (_isProcessingLabel(entry.value)) entry.key,
      };
      if (!silent || _processingIds.difference(previousProcessing).isNotEmpty) {
        _processingPollAttempts = 0;
      }
      _scheduleProcessingRefresh();

      _setState(() {
        _result = result;
        _isLoading = false;
      });

      if (silent) {
        // Só anuncia o desfecho real: falha não é "concluído" e
        // material que sumiu da lista não anuncia nada.
        final outcomes = <String>{};
        for (final id in previousProcessing.difference(_processingIds)) {
          final label = statusById[id] ?? '';
          if (label.contains('Falha') || label.contains('falhou')) {
            outcomes.add('falha');
          } else if (label.contains('Processado') ||
              label.contains('Publicado') ||
              label.contains('Aprovado') ||
              label.contains('Aguardando revisão')) {
            outcomes.add('concluido');
          }
        }
        if (outcomes.contains('concluido')) {
          _announce(
            'Processamento concluído. '
            'O status do material foi atualizado.',
          );
        }
        if (outcomes.contains('falha')) {
          _announce(
            'O processamento do material falhou. '
            'O status foi atualizado.',
          );
        }
      }

      // Troca de tela/refresh: foco vai para o conteúdo principal e o
      // título da tela é anunciado, para o leitor de tela não ficar preso
      // no elemento da tela anterior.
      final title = result.screen.title.trim();
      final announcement =
          (isRefresh || _hasLoadedOnce ? 'Tela atualizada: $title' : title) +
          _listCountSuffix();
      final shouldFocus = !silent && (widget.focusContentOnLoad || isRefresh);
      _hasLoadedOnce = true;
      if (shouldFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _contentFocusNode.requestFocus();
          if (title.isNotEmpty) _announce(announcement);
        });
      }
    } catch (error) {
      if (!mounted) return;
      if (silent) {
        // Sessão expirada não é transitório: para o polling em vez
        // de buscar para sempre escondendo o erro de autenticação.
        if ('$error'.contains('precisa entrar')) {
          _processingRefreshTimer?.cancel();
          _announce(
            'Sua sessão expirou. Entre novamente para '
            'acompanhar o processamento.',
          );
          return;
        }
        // Falha transitória no polling: mantém a tela e tenta de novo.
        _scheduleProcessingRefresh();
        return;
      }
      _setState(() {
        _error = error;
        _isLoading = false;
      });
      // Canal único de anúncio: a região viva do estado de erro no
      // corpo da tela. Anunciar aqui também duplicava a leitura.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _errorFocusNode.requestFocus();
      });
    } finally {
      _loadInProgress = false;
      unawaited(_refreshSession());
    }
  }

  /// Anuncia uma mensagem ao leitor de tela (API atual, por view;
  /// SemanticsService.announce foi descontinuado).
  void _announce(String message, {bool assertive = false}) {
    if (!mounted || message.trim().isEmpty) return;
    if (!MediaQuery.supportsAnnounceOf(context)) return;
    SemanticsService.sendAnnouncement(
      View.of(context),
      message,
      Directionality.of(context),
      assertiveness: assertive ? Assertiveness.assertive : Assertiveness.polite,
    );
  }

  /// Mostra uma mensagem visível E anunciada por UM canal só: a
  /// região viva do SnackBar. (Antes também chamava sendAnnouncement
  /// com o mesmo texto e o leitor lia a mensagem duas vezes.)
  /// Com [focusContent], o foco também volta ao conteúdo principal
  /// (sucesso/erro de envio), sem anúncio extra do título.
  ///
  /// Tempo operável (WCAG 2.2.1), sem ação inalcançável no fim do
  /// Tab: mensagem importante ([assertive]: erros e o caminho do
  /// arquivo baixado) é PERSISTENTE — fica até a pessoa fechar no
  /// botão "Fechar mensagem" ou com Esc. Mensagem comum fica 20s e
  /// tem "Manter mensagem", que cancela o prazo sem reexibir (e sem
  /// reanunciar) a mensagem. Alt+M leva o foco direto a esses
  /// botões de qualquer ponto da tela; fechar devolve o foco a onde
  /// a pessoa estava. Mensagem nova substitui a anterior em vez de
  /// enfileirar atrás de uma mantida. Ver [_MessageBar].
  void _showMessage(
    String message, {
    bool assertive = false,
    bool focusContent = false,
  }) {
    if (!mounted) return;
    _MessageBar.show(
      context,
      message,
      persistent: assertive,
      shortcutsEnabled: _preferences.keyboardShortcutsEnabled,
      // Destino do foco se a mensagem fechar/expirar/for substituída
      // com o foco nos botões dela sem ter vindo do Alt+M: o conteúdo
      // desta tela, nunca o início da ordem de Tab (skip link).
      fallbackFocus: _contentFocusNode,
    );
    if (focusContent) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusMainContent(announceTitle: false);
      });
    }
  }

  /// Traduz erros técnicos para uma frase compreensível. Nunca exibir
  /// `'$error'`, códigos internos ou stack traces para o usuário.
  String _friendlyError(Object error, String action) {
    // Mensagem do servidor já escrita para o usuário é aproveitada,
    // sem o invólucro técnico: "Exception: ..." cru nunca vai para
    // a tela, e código HTTP solto na frase também não.
    if (error is ApiException) {
      final message = error.message.trim().replaceFirst(
        RegExp(r'^(Api)?Exception:\s*'),
        '',
      );
      final looksTechnical =
          message.isEmpty ||
          message.contains('ApiException(') ||
          message.contains('\n#') ||
          RegExp(r'\b(400|401|403|404|409|413|422|500|502|503)\b')
              .hasMatch(message);
      if (!looksTechnical) return message;
    }
    final text = error.toString().toLowerCase();
    if (text.contains('socket') ||
        text.contains('connection') ||
        text.contains('network') ||
        text.contains('timeout') ||
        text.contains('timed out')) {
      return 'Sem conexão com o servidor ao $action. '
          'Verifique sua internet e tente novamente.';
    }
    if (text.contains('401') ||
        text.contains('403') ||
        text.contains('unauthorized') ||
        text.contains('forbidden')) {
      return 'Você não tem permissão para $action. '
          'Entre novamente e tente outra vez.';
    }
    if (text.contains('404')) {
      return 'Não encontramos o que você procura ao $action.';
    }
    if (text.contains('500') || text.contains('502') || text.contains('503')) {
      return 'O servidor teve um problema ao $action. '
          'Tente novamente em alguns minutos.';
    }
    return 'Não foi possível $action. Tente novamente.';
  }
}
