import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/core/services/voice_level.dart';
import 'package:ai_language_app/core/services/whisper_audio.dart';
import 'package:ai_language_app/features/conversation/chat_widgets.dart';

// Áudio de 16 bits: um tom de [seconds] segundos com a amplitude dada.
Uint8List _tone(double seconds, double amplitude, {int rate = 16000}) {
  final n = (seconds * rate).round();
  final data = ByteData(n * 2);
  for (var i = 0; i < n; i++) {
    final v = amplitude * sin(2 * pi * 220 * i / rate);
    data.setInt16(i * 2, v.round(), Endian.little);
  }
  return data.buffer.asUint8List();
}

void main() {
  test('volume do microfone: 0 no silêncio, perto de 1 na fala forte', () {
    expect(micLevel(100, 100), 0);
    expect(micLevel(50, 100), 0); // abaixo do ruído de fundo
    expect(micLevel(1900, 100), closeTo(0.51, 0.01));
    expect(micLevel(9000, 100), 1);
  });

  test('o detector informa o volume do último trecho', () {
    final d = SpeechEndDetector();
    d.add(_tone(0.2, 80)); // quase silêncio
    expect(d.lastLevel, lessThan(0.05));
    d.add(_tone(0.2, 6000)); // fala
    expect(d.lastLevel, greaterThan(0.5));
    d.add(_tone(0.2, 80)); // silêncio de novo: o volume desce
    expect(d.lastLevel, lessThan(0.5));
  });

  test('envelope da fala da IA: acompanha o volume ao longo do tempo', () {
    const rate = 22050;
    final samples = Float32List(rate * 2); // 2 s
    for (var i = 0; i < samples.length; i++) {
      // 1ª metade baixa, 2ª metade alta.
      final amp = i < rate ? 0.05 : 0.5;
      samples[i] = amp * sin(2 * pi * 220 * i / rate);
    }
    final env = speechEnvelope(samples, rate);
    // 2 s a cada 40 ms = 50 passos.
    expect(env.length, 50);
    expect(env.first, lessThan(0.25));
    expect(env.last, greaterThan(0.9));
    expect(env.every((v) => v >= 0 && v <= 1), isTrue);
  });

  test('envelope de áudio mudo é zero, sem dividir por zero', () {
    final env = speechEnvelope(Float32List(16000), 16000);
    expect(env, everyElement(0));
  });

  testWidgets('círculo e contorno aceitam o volume e reagem a ele',
      (tester) async {
    final level = ValueNotifier<double>(0);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Stack(children: [
          Center(
              child: AiOrb(
                  color: ChatColors.listening, energy: 0.6, level: level)),
          Positioned.fill(
              child: ScreenGlow(
                  color: ChatColors.listening, energy: 0.6, level: level)),
        ]),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    level.value = 1; // voz forte
    await tester.pump(const Duration(milliseconds: 300));
    level.value = 0; // silêncio
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });
}
