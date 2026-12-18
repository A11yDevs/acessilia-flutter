import 'dart:math' as math;

/// Eventos de navegação que têm som.
enum Earcon {
  scopeEnter,
  scopeExit,
  depth,
  boundary,
  leaf,
  error,
  diagnostic,
  indent,
  modeSwitch,

  /// Abre nós sem sair do lugar (`*`).
  expand,

  /// Recolhe o nó focado sem sair dele (seta para a esquerda num nó aberto).
  collapse,

  /// Enter: o trecho do nó foi selecionado no editor.
  select,
}

enum Waveform { sine, triangle, square, sawtooth, noise }

/// Um tom (ou ruído) dentro de um earcon.
class ToneSpec {
  const ToneSpec({
    required this.waveform,
    required this.startMs,
    required this.durationMs,
    this.frequency = 0,
    this.frequencyEnd,
    this.attackMs = 5,
    this.releaseMs = 20,
    this.gainDb = -18,
    this.lowpassHz,
    this.bandpassHz,
    this.bandpassQ = 4,
  });

  final Waveform waveform;
  final double startMs;
  final double durationMs;

  /// Frequência em Hz; ignorada para ruído.
  final double frequency;

  /// Se definida, a frequência desliza linearmente até este valor (glissando).
  final double? frequencyEnd;
  final double attackMs;
  final double releaseMs;

  /// Ganho em dBFS (0 = escala cheia).
  final double gainDb;
  final double? lowpassHz;
  final double? bandpassHz;
  final double bandpassQ;

  double get linearGain => math.pow(10, gainDb / 20).toDouble();
  double get endMs => startMs + durationMs;
}

/// Especificação acústica completa de um earcon. É dado, não código: a web
/// toca com Web Audio API e o nativo sintetiza PCM a partir do mesmo valor.
class EarconSpec {
  const EarconSpec(this.earcon, this.tones);

  final Earcon earcon;
  final List<ToneSpec> tones;

  double get durationMs => tones.map((t) => t.endMs).fold<double>(0, math.max);

  /// Frequência do tom de profundidade: 330 Hz × 2^(2·nível/12).
  static double depthFrequency(int level) => 330 * math.pow(2, (2 * level) / 12).toDouble();

  static EarconSpec forEvent(Earcon e, {int level = 0, int indentDelta = 0}) {
    switch (e) {
      case Earcon.scopeEnter:
        return const EarconSpec(Earcon.scopeEnter, <ToneSpec>[
          ToneSpec(waveform: Waveform.sine, startMs: 0, durationMs: 40, frequency: 440),
          ToneSpec(waveform: Waveform.sine, startMs: 40, durationMs: 40, frequency: 660),
        ]);
      case Earcon.scopeExit:
        return const EarconSpec(Earcon.scopeExit, <ToneSpec>[
          ToneSpec(waveform: Waveform.sine, startMs: 0, durationMs: 40, frequency: 660),
          ToneSpec(waveform: Waveform.sine, startMs: 40, durationMs: 40, frequency: 440),
        ]);
      case Earcon.depth:
        return EarconSpec(Earcon.depth, <ToneSpec>[
          ToneSpec(
            waveform: Waveform.triangle,
            startMs: 0,
            durationMs: 30,
            frequency: depthFrequency(level),
            attackMs: 3,
            releaseMs: 15,
            gainDb: -24,
          ),
        ]);
      case Earcon.boundary:
        return const EarconSpec(Earcon.boundary, <ToneSpec>[
          ToneSpec(
            waveform: Waveform.square,
            startMs: 0,
            durationMs: 60,
            frequency: 110,
            attackMs: 2,
            releaseMs: 40,
            gainDb: -20,
            lowpassHz: 800,
          ),
        ]);
      case Earcon.leaf:
        return const EarconSpec(Earcon.leaf, <ToneSpec>[
          ToneSpec(
            waveform: Waveform.noise,
            startMs: 0,
            durationMs: 12,
            attackMs: 1,
            releaseMs: 8,
            gainDb: -22,
            bandpassHz: 2000,
          ),
        ]);
      case Earcon.error:
        return const EarconSpec(Earcon.error, <ToneSpec>[
          ToneSpec(
            waveform: Waveform.sawtooth,
            startMs: 0,
            durationMs: 120,
            frequency: 220,
            releaseMs: 60,
            gainDb: -21,
            lowpassHz: 1200,
          ),
          ToneSpec(
            waveform: Waveform.sawtooth,
            startMs: 0,
            durationMs: 120,
            frequency: 233,
            releaseMs: 60,
            gainDb: -21,
            lowpassHz: 1200,
          ),
        ]);
      case Earcon.diagnostic:
        return const EarconSpec(Earcon.diagnostic, <ToneSpec>[
          ToneSpec(
            waveform: Waveform.triangle,
            startMs: 0,
            durationMs: 25,
            frequency: 880,
            attackMs: 2,
            releaseMs: 10,
            gainDb: -22,
          ),
          ToneSpec(
            waveform: Waveform.triangle,
            startMs: 55,
            durationMs: 25,
            frequency: 880,
            attackMs: 2,
            releaseMs: 10,
            gainDb: -22,
          ),
        ]);
      case Earcon.indent:
        final delta = indentDelta.clamp(-4, 4);
        return EarconSpec(Earcon.indent, <ToneSpec>[
          ToneSpec(
            waveform: Waveform.sine,
            startMs: 0,
            durationMs: 50,
            frequency: 520,
            frequencyEnd: 520 + 40.0 * delta,
            gainDb: -22,
          ),
        ]);
      // Expandir e recolher deslizam a frequência (triângulo, curto), para não
      // se confundir com entrar e sair, que são dois tons em degrau.
      case Earcon.expand:
        return const EarconSpec(Earcon.expand, <ToneSpec>[
          ToneSpec(
            waveform: Waveform.triangle,
            startMs: 0,
            durationMs: 45,
            frequency: 587,
            frequencyEnd: 784,
            attackMs: 3,
            releaseMs: 15,
            gainDb: -22,
          ),
        ]);
      case Earcon.collapse:
        return const EarconSpec(Earcon.collapse, <ToneSpec>[
          ToneSpec(
            waveform: Waveform.triangle,
            startMs: 0,
            durationMs: 45,
            frequency: 784,
            frequencyEnd: 587,
            attackMs: 3,
            releaseMs: 15,
            gainDb: -22,
          ),
        ]);
      case Earcon.select:
        return const EarconSpec(Earcon.select, <ToneSpec>[
          ToneSpec(
            waveform: Waveform.sine,
            startMs: 0,
            durationMs: 30,
            frequency: 1047,
            attackMs: 2,
            releaseMs: 15,
            gainDb: -22,
          ),
          ToneSpec(
            waveform: Waveform.sine,
            startMs: 30,
            durationMs: 30,
            frequency: 1319,
            attackMs: 2,
            releaseMs: 20,
            gainDb: -22,
          ),
        ]);
      case Earcon.modeSwitch:
        return const EarconSpec(Earcon.modeSwitch, <ToneSpec>[
          ToneSpec(
            waveform: Waveform.noise,
            startMs: 0,
            durationMs: 8,
            attackMs: 1,
            releaseMs: 5,
            gainDb: -22,
            bandpassHz: 3000,
          ),
          ToneSpec(
            waveform: Waveform.noise,
            startMs: 48,
            durationMs: 8,
            attackMs: 1,
            releaseMs: 5,
            gainDb: -22,
            bandpassHz: 3000,
          ),
        ]);
    }
  }
}
