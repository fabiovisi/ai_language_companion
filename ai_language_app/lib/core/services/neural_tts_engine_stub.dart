import 'neural_voices.dart';

/// Áudio gerado: WAV pronto para tocar, duração e tempo que levou para gerar.
typedef GeneratedSpeech = ({
  String path,
  Duration length,
  Duration took,
  List<double> envelope, // volume a cada envelopeHop, para o círculo pulsar
});

/// No navegador não há vozes neurais: [create] devolve null e o app usa a
/// voz do navegador.
class NeuralTtsEngine {
  static Future<NeuralTtsEngine?> create() async => null;

  String get voicesDir => '';

  bool hasVoice(NeuralVoice voice) => false;
  VoiceStatus statusOf(NeuralVoice voice) => VoiceStatus.missing;

  Future<GeneratedSpeech> synthesize(
          NeuralVoice voice, String text, double speed) =>
      throw UnsupportedError('Vozes neurais não existem no navegador');

  Future<void> download(NeuralVoice voice,
          {void Function(double progress)? onProgress,
          void Function()? onInstalling}) =>
      throw UnsupportedError('Vozes neurais não existem no navegador');

  Future<void> delete(NeuralVoice voice) async {}
}
