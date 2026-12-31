import 'dart:typed_data';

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

  test('acerto (sino, agudo, subindo) e erro (campainha, grave, descendo)', () {
    final success = Cue.success.notes, fail = Cue.fail.notes;
    expect(success.last.$1, greaterThan(success.first.$1)); // sobe
    expect(fail.last.$1, lessThan(fail.first.$1)); // desce
    expect(success.first.$1, greaterThan(fail.first.$1 * 4)); // bem distantes
    expect(Cue.success.tone, CueTone.bell);
    expect(Cue.fail.tone, CueTone.buzz);
    // Mais altos que os avisos discretos de "pode falar".
    expect(Cue.success.volume, greaterThan(Cue.listen.volume));
    expect(Cue.fail.volume, greaterThan(Cue.listen.volume));
    for (final cue in [Cue.success, Cue.fail]) {
      final ms = cue.notes.fold<int>(0, (sum, n) => sum + n.$2);
      expect(ms, lessThan(700)); // ainda curtos
    }
  });

  test('o som não estoura (fica dentro do volume máximo)', () {
    for (final cue in Cue.values) {
      final wav = cueWav(cue);
      final data = ByteData.sublistView(wav, 44);
      for (var i = 0; i + 1 < data.lengthInBytes; i += 2) {
        expect(data.getInt16(i, Endian.little).abs(), lessThan(32767));
      }
    }
  });

  test('os dois avisos são diferentes', () {
    expect(buildCueWav(Cue.listen.notes), isNot(buildCueWav(Cue.heard.notes)));
  });
}
