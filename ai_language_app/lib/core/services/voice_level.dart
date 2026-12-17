import 'dart:math';

import 'package:flutter/foundation.dart';

/// Volume da voz neste instante, de 0 (silêncio) a 1 (voz forte): a do aluno
/// enquanto o microfone grava, ou a da IA enquanto a voz natural toca. O
/// círculo da IA e o contorno da tela pulsam com ele.
final voiceLevel = ValueNotifier<double>(0);

/// Passo do volume ao longo da fala da IA ([speechEnvelope]).
const envelopeHop = Duration(milliseconds: 40);

/// Volume (0 a 1) de uma janela de áudio de 16 bits: quanto ela passa do
/// ruído de fundo. Uma fala normal fica entre 0,3 e 1.
double micLevel(double rms, double noiseFloor) =>
    ((rms - noiseFloor) / 3500).clamp(0.0, 1.0);

/// Volume da fala gerada, a cada [envelopeHop], para acompanhar o áudio
/// enquanto ele toca. Normalizado pelo trecho mais forte (0 a 1).
List<double> speechEnvelope(Float32List samples, int sampleRate) {
  final hop = max(1, sampleRate * envelopeHop.inMilliseconds ~/ 1000);
  final rms = <double>[];
  for (var i = 0; i < samples.length; i += hop) {
    final end = min(i + hop, samples.length);
    var sum = 0.0;
    for (var j = i; j < end; j++) {
      sum += samples[j] * samples[j];
    }
    rms.add(sqrt(sum / (end - i)));
  }
  final peak = rms.fold<double>(0, max);
  if (peak < 1e-4) return List.filled(rms.length, 0.0);
  return [for (final v in rms) (v / peak).clamp(0.0, 1.0)];
}
