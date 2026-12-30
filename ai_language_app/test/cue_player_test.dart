import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/core/services/cue_player.dart';

void main() {
  test('gera um WAV válido com a duração das notas', () {
    final wav = buildCueWav(Cue.listen.notes);
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
    // 220 ms a 22050 Hz, 16 bits: 4851 amostras.
    final samples = 22050 * 90 ~/ 1000 + 22050 * 130 ~/ 1000;
    expect(wav.length, 44 + samples * 2);
  });

  test('os dois avisos são diferentes', () {
    expect(buildCueWav(Cue.listen.notes), isNot(buildCueWav(Cue.heard.notes)));
  });
}
