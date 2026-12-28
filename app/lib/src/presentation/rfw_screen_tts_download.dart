part of 'rfw_screen_page.dart';

// Eventos de TTS/download e logout.
// Etapa 12: métodos extraídos de _RfwScreenPageState sem mudar
// comportamento (extension na mesma biblioteca via part; campos,
// initState/dispose e build continuam na classe).

extension _RfwScreenTtsDownload on _RfwScreenPageState {
  Future<void> _handleTtsEvent(DynamicMap arguments) async {
    // Toque repetido enquanto já gera: não gera de novo, mas também
    // não é silêncio — a pessoa ouve que já está em andamento.
    if (_isGeneratingAudio) {
      _announce('O áudio já está sendo gerado. Aguarde.');
      return;
    }
    final api = widget.apiService;
    final text = arguments['text'] as String?;
    if (api == null || text == null || text.trim().isEmpty) {
      _setAudioError(
        'Não há texto para ler em voz alta nesta tela.',
        retryArguments: arguments,
      );
      return;
    }
    _lastTtsArguments = arguments;
    _lastAudioUrl = null;
    final voice = arguments['voice'] as String? ?? 'pt_BR-cadu-medium';
    final rate = (arguments['rate'] as num?)?.toDouble() ?? 1.0;
    _setState(() => _audioError = null);
    _setGeneratingAudio(true, busyKey: arguments['busyKey'] as String?);
    _announce('Gerando o áudio do texto. Aguarde.');
    try {
      final result = await api.synthesizeTts(
        text: text,
        voice: voice,
        rate: rate,
      );
      if (!mounted) return;
      if (result.audioBytes.isEmpty) {
        _setAudioError(
          'O servidor não devolveu áudio para este texto. '
          'Tente novamente.',
          retryArguments: arguments,
        );
        return;
      }
      _setState(() {
        unawaited(_audioPlayer.pause().catchError((_) {}));
        _lastAudioBytes = result.audioBytes;
        _loadedAudioBytes = null;
        _isPlaying = false;
      });
      _setGeneratingAudio(false);
      _announce('Áudio pronto. Use o botão Ouvir áudio para reproduzir.');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _audioPlayFocusNode.requestFocus();
      });
    } catch (error) {
      if (!mounted) return;
      _setAudioError(
        _friendlyError(error, 'gerar o áudio do texto'),
        retryArguments: arguments,
      );
    }
  }

  Future<void> _handlePlayAudioEvent(DynamicMap arguments) async {
    if (_isGeneratingAudio) {
      _announce('O áudio já está sendo gerado. Aguarde.');
      return;
    }
    final url = arguments['url'] as String?;
    if (url == null || url.isEmpty) {
      _setAudioError('Não há áudio para reproduzir nesta tela.');
      return;
    }
    _lastAudioUrl = url;
    _lastTtsArguments = null;
    _setState(() => _audioError = null);
    _setGeneratingAudio(true, busyKey: arguments['busyKey'] as String?);
    _announce('Baixando o áudio. Aguarde.');
    try {
      final bytes = await widget.repository.downloadAudio(url);
      if (!mounted) return;
      if (bytes == null || bytes.isEmpty) {
        _setAudioError(
          'Não foi possível baixar o áudio. Verifique a conexão e '
          'tente novamente.',
          retryUrl: url,
        );
        return;
      }
      _setState(() {
        unawaited(_audioPlayer.pause().catchError((_) {}));
        _lastAudioBytes = bytes;
        _loadedAudioBytes = null;
        _isPlaying = false;
      });
      _setGeneratingAudio(false);
      _announce('Áudio pronto. Use o botão Ouvir áudio para reproduzir.');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _audioPlayFocusNode.requestFocus();
      });
    } catch (error) {
      if (!mounted) return;
      _setAudioError(_friendlyError(error, 'baixar o áudio'), retryUrl: url);
    }
  }

  /// Evento `download` {url, filename} da tela (ex.: baixar backup):
  /// baixa com o Bearer da sessão só da mesma origem do servidor,
  /// salva o arquivo, tenta abrir e anuncia cada etapa. O foco fica
  /// onde a pessoa está (no botão), sem roubar a navegação.
  Future<void> _handleDownloadEvent(DynamicMap arguments) async {
    if (_isDownloading) {
      _announce('Um download já está em andamento. Aguarde.');
      return;
    }
    final url = arguments['url'] as String?;
    if (url == null || url.trim().isEmpty) {
      _showMessage('Não há arquivo para baixar nesta tela.', assertive: true);
      return;
    }
    final filename = sanitizeDownloadFilename(
      arguments['filename'] as String?,
      fallback: _filenameFromUrl(url),
    );
    _setDownloading(true, busyKey: arguments['busyKey'] as String?);
    _announce('Baixando o arquivo $filename. Aguarde.');
    try {
      final bytes = await widget.repository.downloadFile(url);
      final saved = await saveAndOpenDownload(bytes: bytes, filename: filename);
      if (!mounted) return;
      final where = saved.path == null
          ? 'Arquivo ${saved.filename} baixado.'
          : 'Arquivo ${saved.filename} baixado e salvo em '
                '${saved.path}.';
      // O caminho onde o arquivo foi salvo é informação que a pessoa
      // precisa reler no seu ritmo: persistente até fechar.
      _showMessage(
        saved.opened ? '$where Abrindo o arquivo.' : where,
        assertive: true,
      );
    } catch (error) {
      if (!mounted) return;
      final message = error is RfwSubmitException
          ? error.message
          : error is StateError
          ? error.message
          : _friendlyError(error, 'baixar o arquivo');
      _showMessage(message, assertive: true);
    } finally {
      if (mounted) _setDownloading(false);
    }
  }

  /// Nome de reserva a partir do último trecho do caminho da URL.
  String _filenameFromUrl(String url) {
    final segments = Uri.tryParse(url)?.pathSegments ?? const <String>[];
    for (final segment in segments.reversed) {
      if (segment.contains('.')) return segment;
    }
    return 'arquivo-baixado';
  }

  /// Erro de áudio/TTS tratado na tela: mensagem visível em região viva,
  /// anunciada, com botão de tentar de novo focado — nunca só um aviso
  /// passageiro nem silêncio.
  void _setAudioError(
    String message, {
    DynamicMap? retryArguments,
    String? retryUrl,
  }) {
    if (!mounted) return;
    if (retryArguments != null) _lastTtsArguments = retryArguments;
    if (retryUrl != null) _lastAudioUrl = retryUrl;
    _setState(() => _audioError = message);
    _setGeneratingAudio(false);
    // Canal único: a região viva do cartão de erro. O foco vai ao
    // botão de tentar de novo (que anuncia o próprio rótulo); um
    // sendAnnouncement aqui lia o erro duas vezes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _audioRetryFocusNode.requestFocus();
    });
  }

  Future<void> _retryAudio() async {
    if (_isGeneratingAudio || _audioControlBusy) {
      _announce('O áudio já está sendo gerado. Aguarde.');
      return;
    }
    final ttsArguments = _lastTtsArguments;
    if (ttsArguments != null) {
      await _handleTtsEvent(ttsArguments);
      return;
    }
    final url = _lastAudioUrl;
    if (url != null) {
      await _handlePlayAudioEvent(<String, Object>{'url': url});
      return;
    }
    // Erro foi na reprodução do áudio já gerado: tenta reproduzir de novo.
    if (_lastAudioBytes != null) {
      _setState(() => _audioError = null);
      await _togglePlayback();
    }
  }

  /// "Sair" desloga de verdade: encerra a sessão no servidor, limpa token
  /// e cache de telas, descarta a pilha de navegação e vai para o login.
  /// Preferências de acessibilidade locais são mantidas (valem pré-login).
  Future<void> _handleLogout() async {
    if (_isLoggingOut) {
      _announce('Você já está saindo da conta. Aguarde.');
      return;
    }
    _isLoggingOut = true;
    _processingRefreshTimer?.cancel();
    if (mounted) _setState(() {});
    try {
      await _audioPlayer.stop();
    } catch (_) {
      // Áudio já parado: segue o logout.
    }
    try {
      await widget.apiService?.logout();
    } catch (_) {
      // O logout local abaixo acontece de qualquer forma.
    }
    await widget.repository.clearCachedScreensAndSession();
    _formValues.clear();
    _lastAudioBytes = null;
    _loadedAudioBytes = null;
    unawaited(deleteAudioSourceUri(_loadedAudioUri));
    _loadedAudioUri = null;
    _audioError = null;
    if (!mounted) return;
    _announce('Você saiu da sua conta.');
    await Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (_) => RfwScreenPage(
          screenId: 'login',
          repository: widget.repository,
          apiService: widget.apiService,
          preferences: _preferences,
          onPreferencesChanged: _applyPreferences,
        ),
      ),
      (route) => false,
    );
  }
}
