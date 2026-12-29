part of 'rfw_screen_page.dart';

// Eventos SDUI, preferências e diálogo de upload de material.
// Etapa 12: métodos extraídos de _RfwScreenPageState sem mudar
// comportamento (extension na mesma biblioteca via part; campos,
// initState/dispose e build continuam na classe).

extension _RfwScreenEventsUpload on _RfwScreenPageState {
  Future<void> _handleEvent(String name, DynamicMap arguments) async {
    switch (name) {
      case 'logout':
      case 'signOut':
        await _handleLogout();
      case 'navigate':
        // "Sair" disfarçado de navegação também desloga de verdade.
        if (arguments['logout'] == true) {
          await _handleLogout();
          return;
        }
        final targetScreenId = arguments['screenId'] as String?;
        if (targetScreenId == null || targetScreenId.isEmpty) return;
        // Cancelar/Voltar que navega (discardForm da tela) também
        // confirma o descarte do formulário editado, como o
        // botão Voltar e o voltar do sistema.
        if (arguments['discardForm'] == true &&
            _formIsDirty &&
            !await _confirmDiscardEditedForm('sair desta tela')) {
          return;
        }
        if (arguments['discardForm'] == true) _markFormSaved();
        // O diálogo de descarte acima é um gap assíncrono: sem esta
        // guarda o Navigator.of(context) abaixo usa um context que
        // pode já ter saído da árvore (use_build_context_synchronously).
        if (!mounted) return;

        final query = <String, String>{};
        for (final entry in arguments.entries) {
          if (entry.key != 'screenId' &&
              entry.key != 'endpoint' &&
              entry.key != 'discardForm' &&
              entry.value != null) {
            query[entry.key] = entry.value.toString();
          }
        }

        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => RfwScreenPage(
              screenId: targetScreenId,
              queryParams: query,
              repository: widget.repository,
              apiService: widget.apiService,
              preferences: _preferences,
              onPreferencesChanged: _applyPreferences,
            ),
          ),
        );
        // Voltou para esta tela: foco e anúncio de onde a pessoa está,
        // em vez de foco perdido no elemento que abriu a outra tela.
        unawaited(_refreshSession());
        if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) {
          final title = _result?.screen.title.trim() ?? '';
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _contentFocusNode.requestFocus();
            if (title.isNotEmpty) {
              _announce('Voltou para: $title${_listCountSuffix()}');
            }
          });
        }
      case 'back':
        // Botão Voltar da tela: mesma confirmação de descarte
        // do voltar do sistema (PopScope), não pop direto.
        await _requestBack();
      case 'refresh':
        await _requestRefresh();
      case 'fieldChanged':
        final key = arguments['key'] as String?;
        final value = arguments['value'];
        if (key != null && value != null) {
          final wasDirty = _formIsDirty;
          _formValues[key] = value;
          // Preferência aplica na hora (não é edição pendente):
          // vira o novo ponto limpo, sem pedir descarte ao sair.
          const preferenceKeys = <String>{
            'highContrast',
            'contrastMode',
            'dyslexiaFont',
            'fontSize',
            'preferredDownloadFormat',
            'readingRuler',
          };
          if (preferenceKeys.contains(key)) {
            _initialFormValues[key] = value;
          }
          // Mexeu numa data: o erro de conjunto (término antes
          // do início) cai até a próxima validação no envio.
          if (key == 'startDate' || key == 'endDate') {
            _formRegistry.clearExternalErrors();
          }
          // Sem fontSizeLabel aqui: o slider do cliente já mostra
          // "Tamanho da fonte: Xpx" ao vivo (visível e anunciado);
          // um segundo rótulo da tela duplicava a leitura.
          _data.update('form', Map<String, Object>.from(_formValues));
          _applyPreferenceField(key, value);
          // PopScope lê o estado editado no build: reconstruir
          // quando ele muda (e rearmar a confirmação se a pessoa
          // voltou a editar depois de um descarte confirmado
          // que não saiu da tela).
          if (_formIsDirty != wasDirty && mounted) {
            _setState(() {
              if (_formIsDirty) _allowPop = false;
            });
          }
        }
      case 'submit':
        final endpoint =
            arguments['endpoint'] as String? ?? '/api/v1/actions/submit';
        await _submitForm(endpoint, arguments);
      case 'tts':
        await _handleTtsEvent(arguments);
      case 'playAudio':
        await _handlePlayAudioEvent(arguments);
      case 'download':
        await _handleDownloadEvent(arguments);
      case 'uploadMaterial':
        await _showUploadMaterialDialog();
    }
  }

  /// Preferências mudam na hora (sem esperar o botão Salvar): contraste,
  /// fonte para dislexia, tamanho da fonte e régua de leitura.
  void _applyPreferenceField(String key, Object value) {
    switch (key) {
      case 'highContrast':
        if (value is bool) {
          _applyPreferences(
            _preferences.copyWith(
              highContrast: value,
              contrastMode: value ? 'high' : 'normal',
            ),
          );
        }
      case 'contrastMode':
        // A tela pode enviar bool (interruptor) ou 'high'/'normal'.
        final high = value == true || value == 'high';
        _applyPreferences(
          _preferences.copyWith(
            highContrast: high,
            contrastMode: high ? 'high' : 'normal',
          ),
        );
      case 'dyslexiaFont':
        if (value is bool) {
          _applyPreferences(_preferences.copyWith(dyslexiaFont: value));
        }
      case 'fontSize':
        if (value is num) {
          _applyPreferences(_preferences.copyWith(fontSize: value.toDouble()));
        }
      case 'readingRuler':
        if (value is bool) {
          _applyPreferences(_preferences.copyWith(readingRuler: value));
        }
      case 'keyboardShortcutsEnabled':
        if (value is bool) {
          _applyPreferences(
            _preferences.copyWith(keyboardShortcutsEnabled: value),
          );
        }
      case 'preferredDownloadFormat':
        if (value is String) {
          _applyPreferences(
            _preferences.copyWith(preferredDownloadFormat: value),
          );
        }
    }
  }

  /// Envio de material (Professor): formulário acessível com título,
  /// disciplina, categoria, descrição e seletor de arquivo; envia
  /// multipart e anuncia o resultado ao leitor de tela.
  /// Retorno VISÍVEL (não só anúncio ao leitor) quando o envio está
  /// bloqueado: diálogo com foco no botão Fechar.
  Future<void> _showUploadBlocked(String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Enviar material'),
        content: Semantics(liveRegion: true, child: Text(message)),
        actions: [
          ElevatedButton(
            autofocus: true,
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  Future<void> _showUploadMaterialDialog() async {
    final api = widget.apiService;
    if (api == null) {
      await _showUploadBlocked('Envio indisponível nesta tela.');
      return;
    }
    List<Map<String, dynamic>> subjects;
    try {
      subjects = await api.uploadSubjects();
    } catch (error) {
      if (mounted) {
        await _showUploadBlocked(
          _friendlyError(error, 'carregar suas disciplinas'),
        );
      }
      return;
    }
    if (!mounted) return;
    if (subjects.isEmpty) {
      await _showUploadBlocked(
        'Você não tem disciplina vinculada para enviar material. '
        'Peça à coordenação para vincular uma turma a você.',
      );
      return;
    }
    final titleController = TextEditingController();
    final descriptionController = TextEditingController();
    final titleFocusNode = FocusNode(debugLabel: 'titulo-do-material');
    final fileFocusNode = FocusNode(debugLabel: 'arquivo-do-material');
    final sendFocusNode = FocusNode(debugLabel: 'enviar-material');
    int? subjectId = subjects.first['id'] as int?;
    var category = 'OUTRO';
    PickedUploadFile? picked;
    var sending = false;
    var picking = false;
    // Erro de cada obrigatório fica associado ao campo/arquivo dele
    // (não um texto solto no fim do diálogo), com o foco levado ao
    // primeiro que falta. Erro do servidor é outra coisa: mensagem
    // amigável em região viva, foco de volta ao botão de enviar.
    String? titleError;
    String? fileError;
    String? serverError;
    // Progresso do envio (0.0 a 1.0); null = ainda não enviando.
    double? uploadProgress;
    const categories = <String, String>{
      'SLIDE': 'Slides',
      'LIVRO': 'Livro',
      'APOSTILA': 'Apostila',
      'EXERCICIO': 'Exercício',
      'AVALIACAO': 'Avaliação',
      'ARTIGO': 'Artigo',
      'OUTRO': 'Outro',
    };
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            Future<void> send() async {
              if (sending || picking) {
                _announce('O envio já está em andamento. Aguarde.');
                return;
              }
              final missingTitle = titleController.text.trim().isEmpty;
              final missingFile = picked == null;
              if (missingTitle || missingFile) {
                setDialogState(() {
                  titleError = missingTitle
                      ? 'Preencha o título do material.'
                      : null;
                  fileError = missingFile
                      ? 'Selecione o arquivo do material.'
                      : null;
                  serverError = null;
                });
                // Foco no que falta, na ordem do formulário: o
                // leitor anuncia o campo/botão já com o erro dele.
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!dialogContext.mounted) return;
                  if (missingTitle) {
                    titleFocusNode.requestFocus();
                  } else {
                    fileFocusNode.requestFocus();
                  }
                });
                return;
              }
              setDialogState(() {
                sending = true;
                titleError = null;
                fileError = null;
                serverError = null;
                uploadProgress = 0;
              });
              try {
                await api.uploadMaterial(
                  title: titleController.text.trim(),
                  subjectId: subjectId!,
                  category: category,
                  filename: picked!.name,
                  bytes: await picked!.readAsBytes(),
                  description: descriptionController.text,
                  onProgress: (fraction) {
                    // Só reconstrói quando o percentual inteiro
                    // muda: progresso fino não vira enxurrada de
                    // rebuild nem de anúncio ao leitor de tela.
                    final percent = (fraction * 100).round();
                    if (!dialogContext.mounted ||
                        percent == ((uploadProgress ?? 0) * 100).round()) {
                      return;
                    }
                    setDialogState(() => uploadProgress = fraction);
                  },
                );
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop();
                }
                _announce(
                  'Material enviado. Ele entrou na fila de processamento.',
                );
                await _loadScreen(isRefresh: true);
              } catch (error) {
                if (!dialogContext.mounted) return;
                setDialogState(() {
                  sending = false;
                  uploadProgress = null;
                  // Nunca a exceção crua: mensagem do servidor
                  // escrita para a pessoa, ou a tradução amigável.
                  serverError = _friendlyError(error, 'enviar o material');
                });
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (dialogContext.mounted) sendFocusNode.requestFocus();
                });
              }
            }

            final scheme = Theme.of(context).colorScheme;
            Widget fieldError(String error) => ExcludeSemantics(
              child: Text(
                error,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: scheme.error),
              ),
            );

            Future<void> pickFile() async {
              if (sending || picking) {
                _announce(
                  sending
                      ? 'O envio já está em andamento. Aguarde.'
                      : 'A seleção de arquivo já está em andamento. '
                            'Aguarde.',
                );
                return;
              }
              setDialogState(() {
                picking = true;
                serverError = null;
              });
              try {
                final result = await pickUploadFile();
                if (result != null && dialogContext.mounted) {
                  setDialogState(() {
                    picked = result;
                    fileError = null;
                  });
                  _announce('Arquivo selecionado: ${result.name}');
                }
              } on StateError catch (error) {
                // Falha ao selecionar é erro DO arquivo: fica
                // associada ao botão, com o foco nele.
                if (dialogContext.mounted) {
                  setDialogState(() => fileError = error.message);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (dialogContext.mounted) {
                      fileFocusNode.requestFocus();
                    }
                  });
                }
              } finally {
                if (dialogContext.mounted) {
                  setDialogState(() => picking = false);
                }
              }
            }

            final fileLabel = picking
                ? 'Selecionando arquivo, aguarde'
                : picked == null
                ? 'Selecionar arquivo (obrigatório)'
                : 'Arquivo selecionado: ${picked!.name}. Trocar arquivo';

            return PopScope(
              canPop: !sending,
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): () {
                    if (!sending) Navigator.of(dialogContext).pop();
                  },
                },
                child: AlertDialog(
                  title: Semantics(
                    header: true,
                    headingLevel: 2,
                    child: const Text('Enviar material'),
                  ),
                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          isRequired: true,
                          hint: titleError,
                          validationResult: titleError != null
                              ? ui.SemanticsValidationResult.invalid
                              : ui.SemanticsValidationResult.none,
                          child: TextField(
                            controller: titleController,
                            focusNode: titleFocusNode,
                            autofocus: true,
                            // Somente leitura durante o envio: o
                            // foco não some como sumiria desabilitado.
                            readOnly: sending,
                            onChanged: (value) {
                              if (titleError != null &&
                                  value.trim().isNotEmpty) {
                                setDialogState(() => titleError = null);
                              }
                            },
                            decoration: InputDecoration(
                              // Obrigatório em texto, não só por cor
                              // ou asterisco.
                              labelText: 'Título do material (obrigatório)',
                              error: titleError == null
                                  ? null
                                  : fieldError(titleError!),
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Semantics(
                          isRequired: true,
                          child: DropdownButtonFormField<int>(
                            initialValue: subjectId,
                            icon: const ExcludeSemantics(
                              child: Icon(Icons.arrow_drop_down),
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Disciplina (obrigatório)',
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              for (final subject in subjects)
                                DropdownMenuItem<int>(
                                  value: subject['id'] as int,
                                  child: Text(
                                    '${subject['code']} - ${subject['name']}',
                                  ),
                                ),
                            ],
                            onChanged: sending
                                ? null
                                : (value) =>
                                      setDialogState(() => subjectId = value),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Semantics(
                          isRequired: true,
                          child: DropdownButtonFormField<String>(
                            initialValue: category,
                            icon: const ExcludeSemantics(
                              child: Icon(Icons.arrow_drop_down),
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Categoria (obrigatório)',
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              for (final entry in categories.entries)
                                DropdownMenuItem<String>(
                                  value: entry.key,
                                  child: Text(entry.value),
                                ),
                            ],
                            onChanged: sending
                                ? null
                                : (value) => setDialogState(
                                    () => category = value ?? 'OUTRO',
                                  ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: descriptionController,
                          readOnly: sending,
                          decoration: const InputDecoration(
                            labelText: 'Descrição (opcional)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 16),
                        AcessiliaFocusLinkedControl(
                          label: fileLabel,
                          hint: picking ? 'Carregando, aguarde' : fileError,
                          headingLevel: null,
                          enabled: !sending && !picking,
                          focusableWhenDisabled: sending || picking,
                          liveRegion: picking,
                          selected: null,
                          isRequired: true,
                          validationResult: fileError != null
                              ? ui.SemanticsValidationResult.invalid
                              : ui.SemanticsValidationResult.none,
                          focusNode: fileFocusNode,
                          onTap: sending || picking ? null : pickFile,
                          buildControl: (focusNode) => OutlinedButton(
                            focusNode: focusNode,
                            // Guarda anuncia; null tiraria o foco.
                            onPressed: pickFile,
                            child: Text(fileLabel),
                          ),
                        ),
                        if (fileError != null) ...[
                          const SizedBox(height: 8),
                          fieldError(fileError!),
                        ],
                        if (sending && uploadProgress != null) ...[
                          const SizedBox(height: 16),
                          // Progresso visível e consultável pelo
                          // leitor (valor semântico), sem live
                          // region: anunciar cada percentual
                          // atropelaria quem usa leitor de tela.
                          Semantics(
                            label: 'Progresso do envio do material',
                            value:
                                '${(uploadProgress! * 100).round()} por cento',
                            child: ExcludeSemantics(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  LinearProgressIndicator(
                                    value: uploadProgress,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Enviando material: '
                                    '${(uploadProgress! * 100).round()}%',
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                        if (serverError != null) ...[
                          const SizedBox(height: 16),
                          Semantics(
                            liveRegion: true,
                            child: Text(serverError!),
                          ),
                        ],
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: sending
                          ? () => _announce(
                              'O envio já está em andamento. Aguarde.',
                            )
                          : () => Navigator.of(dialogContext).pop(),
                      child: const Text('Cancelar'),
                    ),
                    AcessiliaFocusLinkedControl(
                      label: 'Enviar material',
                      hint: sending ? 'Enviando material, aguarde' : null,
                      headingLevel: null,
                      enabled: !sending && !picking,
                      focusableWhenDisabled: sending || picking,
                      liveRegion: sending,
                      selected: null,
                      focusNode: sendFocusNode,
                      onTap: sending || picking ? null : send,
                      buildControl: (focusNode) => ElevatedButton(
                        focusNode: focusNode,
                        // Guarda anuncia; null tiraria o foco de
                        // quem apertou Enviar durante o envio.
                        onPressed: send,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            if (sending) ...<Widget>[
                              const ExcludeSemantics(
                                child: SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            const Text('Enviar material'),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    titleController.dispose();
    descriptionController.dispose();
    titleFocusNode.dispose();
    fileFocusNode.dispose();
    sendFocusNode.dispose();
  }
}
