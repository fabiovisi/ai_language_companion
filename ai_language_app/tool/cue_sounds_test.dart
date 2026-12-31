// Grava os avisos sonoros em arquivos WAV, para ouvir no computador antes de
// testar no aparelho:
//   flutter test tool/cue_sounds_test.dart
// Os arquivos ficam em build/preview/sons/.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/core/services/cue_player.dart';

void main() {
  test('grava os avisos sonoros', () {
    final dir = Directory('build/preview/sons')..createSync(recursive: true);
    for (final cue in Cue.values) {
      File('${dir.path}/${cue.name}.wav').writeAsBytesSync(cueWav(cue));
    }
  });
}
