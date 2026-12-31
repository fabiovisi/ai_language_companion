import 'dart:typed_data';

import 'local_stt_models.dart';

/// Resultado de um reconhecimento no aparelho.
typedef LocalSttResult = ({
  String text,
  Duration took, // tempo só da decodificação
  Duration loaded, // tempo para carregar o modelo (0 se já estava carregado)
});

/// No navegador não há reconhecimento local: [create] devolve null.
class LocalSttEngine {
  static Future<LocalSttEngine?> create() async => null;
  String get modelsDir => '';
  bool hasModel(LocalSttModel model) => false;
  Future<void> warmUp(LocalSttModel model) async {}
  Future<void> download(LocalSttModel model,
          {void Function(double progress)? onProgress}) =>
      throw UnsupportedError('Reconhecimento local não existe no navegador');
  Future<void> delete(LocalSttModel model) async {}
  Future<LocalSttResult> recognize(LocalSttModel model, Uint8List pcm16) =>
      throw UnsupportedError('Reconhecimento local não existe no navegador');
}
