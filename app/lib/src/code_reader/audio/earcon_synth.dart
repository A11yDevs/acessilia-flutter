import 'dart:math' as math;
import 'dart:typed_data';

import 'earcon_spec.dart';

/// Sintetiza um [EarconSpec] em PCM 16 bits mono, para plataformas sem Web
/// Audio. O resultado é determinístico (ruído com semente fixa), o que permite
/// cache e testes.
class EarconSynth {
  const EarconSynth({this.sampleRate = 44100});

  final int sampleRate;

  Float64List render(EarconSpec spec) {
    final total = (spec.durationMs / 1000 * sampleRate).ceil() + 1;
    final out = Float64List(total);
    for (final tone in spec.tones) {
      _renderTone(tone, out);
    }
    for (var i = 0; i < out.length; i++) {
      out[i] = out[i].clamp(-1.0, 1.0);
    }
    return out;
  }

  void _renderTone(ToneSpec t, Float64List out) {
    final start = (t.startMs / 1000 * sampleRate).round();
    final n = (t.durationMs / 1000 * sampleRate).round();
    final attack = math.max(1, (t.attackMs / 1000 * sampleRate).round());
    final release = math.max(1, (t.releaseMs / 1000 * sampleRate).round());
    final rnd = math.Random(7);
    final lp = t.lowpassHz == null ? null : _Biquad.lowpass(t.lowpassHz!, 0.707, sampleRate);
    final bp = t.bandpassHz == null ? null : _Biquad.bandpass(t.bandpassHz!, t.bandpassQ, sampleRate);
    var phase = 0.0;
    for (var i = 0; i < n && start + i < out.length; i++) {
      final progress = n <= 1 ? 0.0 : i / (n - 1);
      final freq = t.frequencyEnd == null ? t.frequency : t.frequency + (t.frequencyEnd! - t.frequency) * progress;
      phase = (phase + freq / sampleRate) % 1.0;
      double s;
      switch (t.waveform) {
        case Waveform.sine:
          s = math.sin(2 * math.pi * phase);
        case Waveform.triangle:
          s = 1 - 4 * (phase - 0.5).abs();
        case Waveform.square:
          s = phase < 0.5 ? 1.0 : -1.0;
        case Waveform.sawtooth:
          s = 2 * phase - 1;
        case Waveform.noise:
          s = rnd.nextDouble() * 2 - 1;
      }
      if (lp != null) s = lp.process(s);
      if (bp != null) s = bp.process(s);
      final env = i < attack ? i / attack : (i > n - release ? math.max(0.0, (n - i) / release) : 1.0);
      out[start + i] += s * env * t.linearGain;
    }
  }

  /// Empacota amostras em um arquivo WAV (PCM 16 bits, mono).
  Uint8List toWav(Float64List samples) {
    final dataLen = samples.length * 2;
    final b = ByteData(44 + dataLen);
    void ascii(int offset, String s) {
      for (var i = 0; i < s.length; i++) {
        b.setUint8(offset + i, s.codeUnitAt(i));
      }
    }

    ascii(0, 'RIFF');
    b.setUint32(4, 36 + dataLen, Endian.little);
    ascii(8, 'WAVE');
    ascii(12, 'fmt ');
    b.setUint32(16, 16, Endian.little);
    b.setUint16(20, 1, Endian.little); // PCM
    b.setUint16(22, 1, Endian.little); // mono
    b.setUint32(24, sampleRate, Endian.little);
    b.setUint32(28, sampleRate * 2, Endian.little);
    b.setUint16(32, 2, Endian.little);
    b.setUint16(34, 16, Endian.little);
    ascii(36, 'data');
    b.setUint32(40, dataLen, Endian.little);
    for (var i = 0; i < samples.length; i++) {
      b.setInt16(44 + i * 2, (samples[i] * 32767).round(), Endian.little);
    }
    return b.buffer.asUint8List();
  }
}

/// Filtro biquad (fórmulas RBJ), o mesmo tipo do BiquadFilterNode da Web Audio.
class _Biquad {
  _Biquad(this.b0, this.b1, this.b2, this.a1, this.a2);

  factory _Biquad.lowpass(double f, double q, int sr) {
    final w = 2 * math.pi * f / sr;
    final alpha = math.sin(w) / (2 * q);
    final c = math.cos(w);
    final a0 = 1 + alpha;
    return _Biquad((1 - c) / 2 / a0, (1 - c) / a0, (1 - c) / 2 / a0, -2 * c / a0, (1 - alpha) / a0);
  }

  factory _Biquad.bandpass(double f, double q, int sr) {
    final w = 2 * math.pi * f / sr;
    final alpha = math.sin(w) / (2 * q);
    final c = math.cos(w);
    final a0 = 1 + alpha;
    return _Biquad(alpha / a0, 0, -alpha / a0, -2 * c / a0, (1 - alpha) / a0);
  }

  final double b0, b1, b2, a1, a2;
  double _x1 = 0, _x2 = 0, _y1 = 0, _y2 = 0;

  double process(double x) {
    final y = b0 * x + b1 * _x1 + b2 * _x2 - a1 * _y1 - a2 * _y2;
    _x2 = _x1;
    _x1 = x;
    _y2 = _y1;
    _y1 = y;
    return y;
  }
}
