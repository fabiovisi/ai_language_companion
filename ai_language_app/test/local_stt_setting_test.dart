import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/core/services/local_stt_models.dart';
import 'package:ai_language_app/domain/models/app_settings.dart';

void main() {
  test('o modelo da aula baixa os arquivos que o motor precisa', () {
    final m = productionSttModel;
    expect(m.multilingual, isTrue);
    expect(m.downloadBase, startsWith('https://'));
    expect(m.files, containsAll(['tokens.txt', 'encoder.int8.onnx']));
    expect(pickTokensFile(m.files), 'tokens.txt');
    expect(pickModelFile(m.files, 'joiner'), 'joiner.int8.onnx');
    expect(m.sizeMb, greaterThan(0));
  });

  test('os modelos só de teste não têm download pelo app', () {
    for (final m in localSttModels.where((m) => m.id != 'parakeet-v3')) {
      expect(m.downloadBase, isNull);
    }
  });

  test('reconhecer no aparelho vem ligado e é guardado', () {
    expect(const AppSettings().localStt, isTrue);
    final off = const AppSettings().copyWith(localStt: false);
    expect(AppSettings.fromJson(off.toJson()).localStt, isFalse);
    // Configuração guardada por uma versão antiga: liga por padrão.
    expect(AppSettings.fromJson(<String, dynamic>{}).localStt, isTrue);
  });
}
