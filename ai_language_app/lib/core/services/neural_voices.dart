// Vozes neurais (geradas no próprio aparelho, sem internet), em teste.
// Cada voz é um pacote do sherpa-onnx (modelo Piper) numa pasta dentro de
// "voices/", na pasta do app no aparelho. Nesta etapa os pacotes são copiados
// à mão (adb push); o download pelo app vem depois.

import 'dart:typed_data';

import '../../domain/models/session_config.dart';
import 'whisper_audio.dart';

class NeuralVoice {
  final String localeId; // ex.: 'pt_BR'
  final String language; // idioma mostrado nas Configurações
  final String name; // nome da voz
  final String folder; // pasta do pacote, dentro de voices/
  final String modelFile; // arquivo .onnx dentro da pasta
  final int sizeMb; // tamanho do download
  final String sample; // frase para ouvir a voz nas Configurações

  /// Versão do pacote que o app espera. Subir este número quando a voz mudar:
  /// quem tem uma versão mais antiga recebe o aviso de atualização.
  final int version;

  /// Ajuste de velocidade da voz (1.0 = como o modelo fala). A voz em
  /// português falava rápido demais para as explicações.
  final double speedFactor;

  const NeuralVoice({
    required this.localeId,
    required this.language,
    required this.name,
    required this.folder,
    required this.modelFile,
    required this.sizeMb,
    required this.sample,
    this.version = 1,
    this.speedFactor = 1.0,
  });

  /// Pacote nos modelos públicos do sherpa-onnx (GitHub).
  Uri get downloadUrl => Uri.parse(
      'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/$folder.tar.bz2');
}

/// Situação do pacote de uma voz no aparelho.
enum VoiceStatus { missing, outdated, ok }

/// Vozes que pedem atenção: as que faltam e as com versão antiga.
List<NeuralVoice> voicesNeedingAttention(
        VoiceStatus Function(NeuralVoice voice) statusOf) =>
    [
      for (final v in neuralVoices)
        if (statusOf(v) != VoiceStatus.ok) v,
    ];

const neuralVoices = [
  NeuralVoice(
    localeId: 'pt_BR',
    language: 'Português (Brasil)',
    name: 'Faber',
    folder: 'vits-piper-pt_BR-faber-medium',
    modelFile: 'pt_BR-faber-medium.onnx',
    sizeMb: 64,
    sample: 'Olá! Esta é a voz que vai explicar as correções e ajudar você.',
    speedFactor: 0.85,
  ),
  NeuralVoice(
    localeId: 'en_US',
    language: 'Inglês (EUA)',
    name: 'Lessac',
    folder: 'vits-piper-en_US-lessac-medium',
    modelFile: 'en_US-lessac-medium.onnx',
    sizeMb: 64,
    sample: "Hi! This is the voice you will hear in your English lessons.",
  ),
];

/// Voz neural do idioma ('pt_BR', 'en-US'...), ou null se não houver.
NeuralVoice? neuralVoiceFor(String localeId) {
  final id = localeId.replaceAll('-', '_').toLowerCase();
  for (final v in neuralVoices) {
    if (v.localeId.toLowerCase() == id) return v;
  }
  return null;
}

/// Velocidade da voz neural (1.0 = normal).
double neuralSpeed(SpeechRate rate) => switch (rate) {
      SpeechRate.normal => 1.0,
      SpeechRate.slow => 0.85,
      SpeechRate.verySlow => 0.7,
    };

/// Põe um silêncio curto no fim do áudio gerado: sem ele, o tocador corta o
/// último som das falas curtas.
Float32List withTrailingSilence(Float32List samples, int sampleRate,
    {Duration silence = const Duration(milliseconds: 250)}) {
  final extra = sampleRate * silence.inMilliseconds ~/ 1000;
  return Float32List(samples.length + extra)..setAll(0, samples);
}

/// Divide o texto em frases, para a primeira começar a tocar enquanto as
/// seguintes são geradas. Ex.: 'Oi! Tudo bem?' → ['Oi!', 'Tudo bem?'].
List<String> splitSentences(String text) => text
    .split(RegExp(r'(?<=[.!?…])\s+'))
    .map((s) => s.trim())
    .where((s) => s.isNotEmpty)
    .toList();

/// WAV (16 bits, mono) a partir das amostras geradas pela voz (-1.0 a 1.0).
Uint8List wavFromFloat32(Float32List samples, int sampleRate) {
  final pcm = ByteData(samples.length * 2);
  for (var i = 0; i < samples.length; i++) {
    final v = (samples[i].clamp(-1.0, 1.0) * 32767).round();
    pcm.setInt16(i * 2, v, Endian.little);
  }
  return wavFromPcm16(pcm.buffer.asUint8List(), sampleRate: sampleRate);
}
