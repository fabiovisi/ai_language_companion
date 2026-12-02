import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ai_language_app/core/services/neural_voices.dart';
import 'package:ai_language_app/domain/models/session_config.dart';

void main() {
  test('voz neural por idioma', () {
    expect(neuralVoiceFor('pt_BR')?.name, 'Faber');
    expect(neuralVoiceFor('en-US')?.name, 'Lessac');
    expect(neuralVoiceFor('es_ES'), isNull); // sem voz: usa a do sistema
  });

  test('texto dividido em frases', () {
    expect(splitSentences('Oi! Tudo bem? Eu vou ao parque.'),
        ['Oi!', 'Tudo bem?', 'Eu vou ao parque.']);
    expect(splitSentences('Uma frase só'), ['Uma frase só']);
    expect(splitSentences('  '), isEmpty);
  });

  test('velocidade da voz', () {
    expect(neuralSpeed(SpeechRate.normal), 1.0);
    expect(neuralSpeed(SpeechRate.verySlow), lessThan(1.0));
  });

  test('WAV gerado a partir das amostras', () {
    final wav = wavFromFloat32(Float32List.fromList([0, 1, -1, 2]), 22050);
    expect(wav.length, 44 + 4 * 2);
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    final data = ByteData.sublistView(wav);
    expect(data.getUint32(24, Endian.little), 22050);
    expect(data.getInt16(46, Endian.little), 32767);
    expect(data.getInt16(48, Endian.little), -32767);
    expect(data.getInt16(50, Endian.little), 32767); // limitado a 1.0
  });
}
