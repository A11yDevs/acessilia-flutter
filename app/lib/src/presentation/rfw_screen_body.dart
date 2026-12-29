part of 'rfw_screen_page.dart';

// Corpo da tela, banner offline e erro de áudio.
// Etapa 12: métodos extraídos de _RfwScreenPageState sem mudar
// comportamento (extension na mesma biblioteca via part; campos,
// initState/dispose e build continuam na classe).

extension _RfwScreenBody on _RfwScreenPageState {
  /// Estado centrado que ROLA quando a fonte é grande (reflow): nada é
  /// cortado em fonte ampliada nem em janela baixa.
  Widget _scrollableCenter(Widget child) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: constraints.maxHeight.isFinite
                  ? constraints.maxHeight
                  : 0,
            ),
            child: Center(
              child: Padding(padding: const EdgeInsets.all(24), child: child),
            ),
          ),
        );
      },
    );
  }

  /// Botão "Voltar" com texto dos estados do cliente (loading/erro):
  /// sem seta na barra, tela empilhada não pode ficar sem saída.
  /// Na raiz (sem para onde voltar) ele não aparece.
  Widget? _clientBackButton() {
    if (!(ModalRoute.of(context)?.canPop ?? false)) return null;
    return OutlinedButton(
      onPressed: () => unawaited(_requestBack()),
      child: const Text('Voltar'),
    );
  }

  Widget _buildBody(RfwScreenData? screen) {
    if (_isLoading) {
      final backButton = _clientBackButton();
      // Anunciado uma vez só: o rótulo vive no indicador e o texto
      // visível sai da árvore de semântica.
      return _scrollableCenter(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const CircularProgressIndicator(
              semanticsLabel: 'Carregando a tela',
            ),
            const SizedBox(height: 16),
            const ExcludeSemantics(child: Text('Carregando a tela…')),
            if (backButton != null) ...<Widget>[
              const SizedBox(height: 24),
              backButton,
            ],
          ],
        ),
      );
    }

    if (_error != null || screen == null) {
      return _scrollableCenter(
        Focus(
          focusNode: _errorFocusNode,
          skipTraversal: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const ExcludeSemantics(child: Icon(Icons.cloud_off, size: 48)),
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                header: true,
                // H2: não duplicar o H1 do título na AppBar.
                headingLevel: 2,
                child: Text(
                  _error == null
                      ? 'Erro ao carregar a tela.'
                      : 'Não foi possível carregar a tela. Verifique a '
                            'conexão e tente novamente.',
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () => _loadScreen(isRefresh: true),
                icon: const ExcludeSemantics(child: Icon(Icons.refresh)),
                label: const Text('Tentar novamente'),
              ),
              if (_clientBackButton() != null) ...<Widget>[
                const SizedBox(height: 12),
                _clientBackButton()!,
              ],
            ],
          ),
        ),
      );
    }

    final showBanner =
        (_result?.isFromCache ?? false) ||
        (_result?.isOfflineFallback ?? false);

    // Contrato SDUI: a raiz de TODA tela rola sozinha (ListView no
    // servidor, inclusive home/details e o fallback offline do
    // cliente). Envolver a tela num SingleChildScrollView do cliente
    // quebrava home/details com "Vertical viewport was given
    // unbounded height" (ListView dentro de rolagem) e gerava
    // milhares de exceções de layout por teste.
    final Widget remote = Form(
      key: _formKey,
      autovalidateMode: _formAttempted
          ? AutovalidateMode.onUserInteraction
          : AutovalidateMode.disabled,
      child: AcessiliaFormScope(
        registry: _formRegistry,
        onSubmitRequested: _submitRequestedFromField,
        child: AcessiliaBusyScope(
          busyKeys: <String>{
            ?_submittingBusyKey,
            ?_generatingBusyKey,
            ?_downloadingBusyKey,
          },
          child: RemoteWidget(
            runtime: _runtime,
            data: _data,
            widget: const FullyQualifiedWidgetName(
              _RfwScreenPageState._mainName,
              'root',
            ),
            onEvent: _handleEvent,
          ),
        ),
      ),
    );

    return Column(
      children: <Widget>[
        if (showBanner) _buildOfflineBanner(),
        if (_isSubmitting)
          const LinearProgressIndicator(semanticsLabel: 'Enviando dados'),
        if (_isGeneratingAudio)
          const LinearProgressIndicator(semanticsLabel: 'Gerando áudio'),
        if (_isDownloading)
          const LinearProgressIndicator(semanticsLabel: 'Baixando arquivo'),
        if (_audioError != null) _buildAudioError(),
        if (_lastAudioBytes != null) _buildAudioPlayer(),
        Expanded(
          child: Focus(
            focusNode: _contentFocusNode,
            // Fora da ordem de Tab: só recebe foco pelo skip link/Alt+1
            // ou ao trocar de tela; o próximo Tab vai ao primeiro
            // elemento interativo do conteúdo.
            skipTraversal: true,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: _contentFocused
                    ? Border.all(
                        color: Theme.of(context).colorScheme.primary,
                        width: 3,
                      )
                    : null,
              ),
              child: remote,
            ),
          ),
        ),
      ],
    );
  }

  /// Aviso de cache/offline que quebra linha com fonte grande (Wrap em
  /// vez da linha fixa do MaterialBanner) e é região viva.
  Widget _buildOfflineBanner() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: scheme.secondaryContainer,
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: <Widget>[
          Semantics(
            liveRegion: true,
            child: Text(
              _result!.isFromCache
                  ? 'Sem conexão. Mostrando a última versão desta tela '
                        'guardada neste aparelho.'
                  : 'Sem conexão no momento. Verifique sua internet.',
              style: TextStyle(color: scheme.onSecondaryContainer),
            ),
          ),
          TextButton(
            onPressed: () => _loadScreen(isRefresh: true),
            child: const Text('Reconectar'),
          ),
        ],
      ),
    );
  }

  /// Erro de TTS/áudio na tela, com tentar de novo (foco vai para ele).
  Widget _buildAudioError() {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Card(
        color: scheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Semantics(
                liveRegion: true,
                child: Text(
                  _audioError!,
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
              ),
              const SizedBox(height: 12),
              Semantics(
                enabled: !_isGeneratingAudio,
                focusable: _isGeneratingAudio ? true : null,
                hint: _isGeneratingAudio ? 'Carregando, aguarde' : null,
                liveRegion: _isGeneratingAudio,
                child: ElevatedButton.icon(
                  focusNode: _audioRetryFocusNode,
                  // Guarda anuncia; null tiraria o foco.
                  onPressed: _retryAudio,
                  icon: const ExcludeSemantics(child: Icon(Icons.refresh)),
                  label: const Text('Tentar gerar o áudio novamente'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
