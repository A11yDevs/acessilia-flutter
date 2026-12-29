part of 'rfw_screen_page.dart';

// Player TTS: controles, seek e velocidade.
// Etapa 12: métodos extraídos de _RfwScreenPageState sem mudar
// comportamento (extension na mesma biblioteca via part; campos,
// initState/dispose e build continuam na classe).

extension _RfwScreenAudioPlayer on _RfwScreenPageState {
  String _formatAudioTime(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  String get _speedLabel =>
      '${_playbackSpeed.toStringAsFixed(2).replaceAll('.', ',')}x';

  Widget _buildAudioPlayer() {
    final actionLabel = _isPlaying ? 'Pausar áudio' : 'Ouvir áudio';
    final duration = _audioPlayer.duration;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const ExcludeSemantics(child: Icon(Icons.audiotrack)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text('Áudio do texto disponível'),
                        Text(
                          _isPlaying
                              ? 'Reproduzindo agora. Pausar mantém a '
                                    'posição; ouvir de novo continua '
                                    'de onde parou.'
                              : 'Use os controles para ouvir, voltar, '
                                    'avançar e ajustar a velocidade.',
                        ),
                      ],
                    ),
                  ),
                  // Um nó nomeado (label, não só tooltip — Etapa
                  // 7/AT-SPI), aria-disabled focável enquanto
                  // carrega: a guarda anuncia, o foco não some.
                  AcessiliaFocusLinkedControl(
                    label: _audioControlBusy
                        ? 'Carregando o áudio, aguarde'
                        : actionLabel,
                    hint: _audioControlBusy ? 'Carregando, aguarde' : null,
                    headingLevel: null,
                    enabled: !_audioControlBusy,
                    liveRegion: _audioControlBusy,
                    selected: null,
                    focusableWhenDisabled: true,
                    focusNode: _audioPlayFocusNode,
                    onTap: _togglePlayback,
                    buildControl: (FocusNode fn) => IconButton(
                      focusNode: fn,
                      tooltip: _audioControlBusy
                          ? 'Carregando o áudio, aguarde'
                          : actionLabel,
                      icon: ExcludeSemantics(
                        child: Icon(
                          _isPlaying ? Icons.pause_circle : Icons.play_circle,
                        ),
                      ),
                      iconSize: 32,
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onPressed: _togglePlayback,
                    ),
                  ),
                ],
              ),
              // Posição/duração e busca: o slider anuncia o tempo em
              // texto (não só a posição visual) e busca ao soltar.
              StreamBuilder<Duration>(
                stream: _audioPlayer.positionStream,
                initialData: _audioPlayer.position,
                builder: (context, snapshot) {
                  final position = snapshot.data ?? Duration.zero;
                  final total = duration ?? Duration.zero;
                  final maxSeconds = total.inMilliseconds / 1000.0;
                  final valueSeconds = maxSeconds <= 0
                      ? 0.0
                      : (_seekDragSeconds ?? position.inMilliseconds / 1000.0)
                            .clamp(0.0, maxSeconds);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      ExcludeSemantics(
                        child: Text(
                          'Posição: ${_formatAudioTime(position)} de '
                          '${_formatAudioTime(total)}',
                        ),
                      ),
                      // Nome no próprio Slider (padrão
                      // _AccessibleSlider): Semantics(label:) em volta
                      // criava um nó de texto solto ao lado de um
                      // slider sem nome. O label carrega posição (a do
                      // arrasto, quando arrastando) e duração; o valor
                      // formatado repete "posição de duração".
                      VisibleFocusOutline(
                        borderRadius: BorderRadius.circular(8),
                        child: Slider(
                          value: valueSeconds,
                          min: 0,
                          max: maxSeconds <= 0 ? 1 : maxSeconds,
                          label:
                              'Posição do áudio: '
                              '${_formatAudioTime(Duration(milliseconds: (valueSeconds * 1000).round()))} '
                              'de ${_formatAudioTime(total)}',
                          semanticFormatterCallback: (value) {
                            final at = Duration(
                              milliseconds: (value * 1000).round(),
                            );
                            return '${_formatAudioTime(at)} de '
                                '${_formatAudioTime(total)}';
                          },
                          onChanged: maxSeconds <= 0
                              ? null
                              : (value) =>
                                    _setState(() => _seekDragSeconds = value),
                          onChangeEnd: maxSeconds <= 0
                              ? null
                              : (value) {
                                  _setState(() => _seekDragSeconds = null);
                                  _seekAudio(
                                    Duration(
                                      milliseconds: (value * 1000).round(),
                                    ),
                                  );
                                },
                        ),
                      ),
                    ],
                  );
                },
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  OutlinedButton.icon(
                    onPressed: () => _seekAudioBy(const Duration(seconds: -10)),
                    icon: const ExcludeSemantics(child: Icon(Icons.replay_10)),
                    label: const Text('Voltar 10 segundos'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _seekAudioBy(const Duration(seconds: 10)),
                    icon: const ExcludeSemantics(child: Icon(Icons.forward_10)),
                    label: const Text('Avançar 10 segundos'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _cyclePlaybackSpeed,
                    icon: const ExcludeSemantics(child: Icon(Icons.speed)),
                    label: Text('Velocidade: $_speedLabel'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _seekAudio(Duration.zero),
                    icon: const ExcludeSemantics(
                      child: Icon(Icons.restart_alt),
                    ),
                    label: const Text('Ouvir do começo'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Carrega a fonte só quando o áudio é novo. Retomar depois de
  /// pausar usa o mesmo player/fonte e continua da posição atual;
  /// se a leitura já terminou, volta ao começo antes de tocar.
  Future<bool> _ensureAudioLoaded() async {
    final bytes = _lastAudioBytes;
    if (bytes == null) return false;
    if (identical(_loadedAudioBytes, bytes) &&
        _audioPlayer.processingState != ProcessingState.idle) {
      if (_audioPlayer.processingState == ProcessingState.completed) {
        await _audioPlayer.seek(Duration.zero);
      }
      return true;
    }
    // Data URI quebra no media_kit/libmpv (Linux/Windows): vira
    // caminho de arquivo inexistente. O helper grava temporário.
    final uri = await audioSourceUriForWavBytes(bytes);
    try {
      await _audioPlayer.setAudioSource(AudioSource.uri(uri));
      await _audioPlayer.setSpeed(_playbackSpeed);
    } catch (_) {
      await deleteAudioSourceUri(uri);
      rethrow;
    }
    final previousUri = _loadedAudioUri;
    _loadedAudioBytes = bytes;
    _loadedAudioUri = uri;
    if (previousUri != uri) unawaited(deleteAudioSourceUri(previousUri));
    return true;
  }

  Future<void> _togglePlayback() async {
    // Trava: toques repetidos durante carregar/pausar/retomar não
    // alternam duas vezes — e a guarda anuncia, não é silêncio.
    if (_audioControlBusy) {
      _announce('Aguarde a operação de áudio terminar.');
      return;
    }
    if (_lastAudioBytes == null) return;
    _setAudioControlBusy(true);
    try {
      if (_audioPlayer.playing &&
          _audioPlayer.processingState != ProcessingState.completed) {
        await _audioPlayer.pause();
        if (mounted) _setState(() => _isPlaying = false);
        return;
      }
      if (!await _ensureAudioLoaded()) return;
      // play() só completa ao pausar/terminar: não aguardar, senão a
      // trava ficaria fechada durante toda a reprodução.
      unawaited(
        _audioPlayer.play().catchError((Object error) {
          if (mounted) {
            _setState(() => _isPlaying = false);
            _setAudioError(_friendlyError(error, 'reproduzir o áudio'));
          }
        }),
      );
      if (mounted) _setState(() => _isPlaying = true);
    } catch (error) {
      if (mounted) {
        _setAudioError(_friendlyError(error, 'reproduzir o áudio'));
      }
    } finally {
      _setAudioControlBusy(false);
    }
  }

  Future<void> _seekAudio(Duration target) async {
    if (_audioControlBusy) {
      _announce('Aguarde a operação de áudio terminar.');
      return;
    }
    if (_lastAudioBytes == null) return;
    _setAudioControlBusy(true);
    try {
      if (!await _ensureAudioLoaded()) return;
      final total = _audioPlayer.duration;
      var clamped = target < Duration.zero ? Duration.zero : target;
      if (total != null && clamped > total) clamped = total;
      await _audioPlayer.seek(clamped);
      if (mounted) _setState(() {});
      _announce('Posição do áudio: ${_formatAudioTime(clamped)}');
    } catch (error) {
      if (mounted) {
        _setAudioError(_friendlyError(error, 'mover a posição do áudio'));
      }
    } finally {
      _setAudioControlBusy(false);
    }
  }

  Future<void> _seekAudioBy(Duration delta) =>
      _seekAudio(_audioPlayer.position + delta);

  Future<void> _cyclePlaybackSpeed() async {
    if (_audioControlBusy) {
      _announce('Aguarde a operação de áudio terminar.');
      return;
    }
    const speeds = <double>[0.75, 1.0, 1.25, 1.5, 2.0];
    final index = speeds.indexOf(_playbackSpeed);
    final next = speeds[(index + 1) % speeds.length];
    _setAudioControlBusy(true);
    try {
      await _audioPlayer.setSpeed(next);
      if (!mounted) return;
      _setState(() => _playbackSpeed = next);
      _announce('Velocidade do áudio: $_speedLabel');
    } catch (error) {
      if (mounted) {
        _setAudioError(_friendlyError(error, 'ajustar a velocidade'));
      }
    } finally {
      _setAudioControlBusy(false);
    }
  }
}
