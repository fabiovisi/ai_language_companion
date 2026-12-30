import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/core/services/local_stt_models.dart';

void main() {
  test('escolhe os arquivos int8 de um modelo Whisper', () {
    const names = [
      'base.en-encoder.onnx',
      'base.en-encoder.int8.onnx',
      'base.en-decoder.onnx',
      'base.en-decoder.int8.onnx',
      'base.en-tokens.txt',
    ];
    expect(pickModelFile(names, 'encoder'), 'base.en-encoder.int8.onnx');
    expect(pickModelFile(names, 'decoder'), 'base.en-decoder.int8.onnx');
    expect(pickTokensFile(names), 'base.en-tokens.txt');
    expect(pickModelFile(names, 'joiner'), isNull);
  });

  test('modelo transducer: nomes simples e tokens.txt', () {
    const names = [
      'encoder.int8.onnx',
      'decoder.int8.onnx',
      'joiner.int8.onnx',
      'tokens.txt',
      'README.md',
    ];
    expect(pickModelFile(names, 'joiner'), 'joiner.int8.onnx');
    expect(pickTokensFile(names), 'tokens.txt');
  });

  test('sem versão int8, usa a que houver', () {
    expect(pickModelFile(['tiny-encoder.onnx'], 'encoder'), 'tiny-encoder.onnx');
    expect(pickTokensFile(['modelo.onnx']), isNull);
  });
}
