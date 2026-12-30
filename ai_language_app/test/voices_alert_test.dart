import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/core/services/neural_voices.dart';

void main() {
  test('avisa das vozes que faltam ou estão desatualizadas', () {
    expect(voicesNeedingAttention((_) => VoiceStatus.ok), isEmpty);
    expect(voicesNeedingAttention((_) => VoiceStatus.missing),
        neuralVoices);
    final onlyPortuguese = voicesNeedingAttention((v) =>
        v.localeId == 'pt_BR' ? VoiceStatus.outdated : VoiceStatus.ok);
    expect(onlyPortuguese.map((v) => v.localeId), ['pt_BR']);
  });

  test('toda voz tem versão positiva', () {
    for (final v in neuralVoices) {
      expect(v.version, greaterThan(0));
    }
  });
}
