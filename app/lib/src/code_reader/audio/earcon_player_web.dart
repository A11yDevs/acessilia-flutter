import 'dart:js_interop';
import 'dart:math' as math;

import 'package:web/web.dart' as web;

import 'earcon_player.dart';
import 'earcon_spec.dart';

EarconPlayer createEarconPlayer() => _WebAudioEarconPlayer();

/// Earcons com a Web Audio API: oscilador (ou ruído) → filtro → ganho com envelope.
class _WebAudioEarconPlayer implements EarconPlayer {
  web.AudioContext? _ctx;
  web.GainNode? _master;
  web.AudioBuffer? _noise;
  final List<web.AudioScheduledSourceNode> _active = <web.AudioScheduledSourceNode>[];

  @override
  double masterGain = 1;

  @override
  bool enabled = true;

  /// O AudioContext nasce no primeiro earcon, que sempre vem de um gesto
  /// (tecla), como os navegadores exigem.
  web.AudioContext _context() {
    final existing = _ctx;
    if (existing != null) return existing;
    final ctx = web.AudioContext();
    final master = ctx.createGain()..connect(ctx.destination);
    final length = (ctx.sampleRate * 0.2).round();
    final noise = ctx.createBuffer(1, length, ctx.sampleRate);
    final data = noise.getChannelData(0).toDart;
    final rnd = math.Random(7);
    for (var i = 0; i < data.length; i++) {
      data[i] = rnd.nextDouble() * 2 - 1;
    }
    // Alguns navegadores devolvem uma cópia em toDart: grava de volta.
    noise.copyToChannel(data.toJS, 0);
    _ctx = ctx;
    _master = master;
    _noise = noise;
    return ctx;
  }

  @override
  Future<void> play(Earcon earcon, {int level = 0, int indentDelta = 0}) async {
    if (!enabled || masterGain <= 0) return;
    final ctx = _context();
    if (ctx.state == 'suspended') await ctx.resume().toDart;
    _master!.gain.value = masterGain;

    for (final node in _active) {
      try {
        node.stop();
      } catch (_) {}
    }
    _active.clear();

    final now = ctx.currentTime;
    final spec = EarconSpec.forEvent(earcon, level: level, indentDelta: indentDelta);
    for (final t in spec.tones) {
      final t0 = now + t.startMs / 1000;
      final t1 = t0 + t.durationMs / 1000;
      final web.AudioScheduledSourceNode source;
      if (t.waveform == Waveform.noise) {
        source = ctx.createBufferSource()..buffer = _noise;
      } else {
        final osc = ctx.createOscillator()..type = t.waveform.name;
        osc.frequency.setValueAtTime(t.frequency, t0);
        if (t.frequencyEnd != null) osc.frequency.linearRampToValueAtTime(t.frequencyEnd!, t1);
        source = osc;
      }
      web.AudioNode tail = source;
      if (t.lowpassHz != null) {
        final f = ctx.createBiquadFilter()
          ..type = 'lowpass'
          ..frequency.value = t.lowpassHz!;
        tail.connect(f);
        tail = f;
      }
      if (t.bandpassHz != null) {
        final f = ctx.createBiquadFilter()
          ..type = 'bandpass'
          ..frequency.value = t.bandpassHz!
          ..Q.value = t.bandpassQ;
        tail.connect(f);
        tail = f;
      }
      final gain = ctx.createGain();
      gain.gain
        ..setValueAtTime(0, t0)
        ..linearRampToValueAtTime(t.linearGain, t0 + t.attackMs / 1000)
        ..setValueAtTime(t.linearGain, math.max(t0 + t.attackMs / 1000, t1 - t.releaseMs / 1000))
        ..linearRampToValueAtTime(0, t1);
      tail.connect(gain);
      gain.connect(_master!);
      source.start(t0);
      source.stop(t1 + 0.01);
      _active.add(source);
    }
  }

  @override
  void dispose() {
    _ctx?.close();
    _ctx = null;
  }
}
