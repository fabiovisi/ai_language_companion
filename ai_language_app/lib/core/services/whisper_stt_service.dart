import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:record/record.dart';

import 'stt_service.dart';
import 'voice_level.dart';
import 'groq_limit.dart';
import 'whisper_audio.dart';

/// Reconhecimento de fala com o Whisper do Groq (nível gratuito, uso pessoal).
///
/// Identifica o idioma falado sozinho: o aluno pode falar no idioma da aula ou
/// no idioma nativo. O áudio fica só na memória e é descartado após o envio.
///
/// A chave é a mesma da IA de conversa:
///   flutter run ... --dart-define=GROQ_API_KEY=$env:GROQ_API_KEY
class WhisperSttService implements SttService {
  static const _apiKey = String.fromEnvironment('GROQ_API_KEY');
  static const _endpoint =
      'https://api.groq.com/openai/v1/audio/transcriptions';
  static const _model = 'whisper-large-v3-turbo';
  static const _sampleRate = 16000;
  static const _requestTimeout = Duration(seconds: 15);

  /// True quando a chave foi informada no comando de execução.
  static bool get isConfigured => _apiKey.isNotEmpty;

  final AudioRecorder _recorder = AudioRecorder();
  final http.Client _client = http.Client();

  Completer<void>? _stopSignal;
  bool _cancelled = false;

  @override
  String get engineName => 'Whisper';

  @override
  String? lastError;

  @override
  String? debugInfo;

  /// Respostas curtas (palavras soltas no exercício de repetir): aceita uma
  /// fala mais curta e termina a escuta mais cedo depois dela.
  bool shortAnswers = false;

  @override
  Future<SttResult> recognize({required String localeId}) async {
    lastError = null;
    debugInfo = null;
    _cancelled = false;

    final bool allowed;
    try {
      allowed = await _recorder.hasPermission();
    } catch (_) {
      lastError = 'microfone indisponível';
      return SttResult.empty;
    }
    if (!allowed) {
      lastError = 'microfone negado';
      return SttResult.empty;
    }

    final pcm = await _record();
    if (pcm == null || _cancelled) return SttResult.empty;
    // Idioma fixo no idioma da aula ('en_US' → 'en'): a identificação
    // automática errava com o sotaque (traduzia a fala, ou dizia que era
    // islandês). Um pedido em português chega traduzido para o idioma da aula,
    // e a IA reconhece o pedido pelo sentido.
    final watch = Stopwatch()..start();
    final result = await _transcribe(wavFromPcm16(pcm, sampleRate: _sampleRate),
        language: localeId.split('_').first.toLowerCase());
    // Só no debug: quanto o Whisper levou depois de a fala terminar.
    final seconds = (watch.elapsedMilliseconds / 1000)
        .toStringAsFixed(1)
        .replaceAll('.', ',');
    debugInfo = '${debugInfo ?? ''} · Whisper $seconds s';
    return result;
  }

  /// Teste de reconhecimento local: grava uma fala (até o silêncio) e devolve o
  /// áudio bruto (mono, 16 kHz, 16 bits). Null se não houve fala.
  Future<Uint8List?> recordPcm() async {
    lastError = null;
    _cancelled = false;
    try {
      if (!await _recorder.hasPermission()) {
        lastError = 'microfone negado';
        return null;
      }
    } catch (_) {
      lastError = 'microfone indisponível';
      return null;
    }
    return _record();
  }

  /// Envia ao Groq um áudio já gravado (o mesmo de [recordPcm]).
  Future<SttResult> transcribePcm(Uint8List pcm, {String? language}) =>
      _transcribe(wavFromPcm16(pcm, sampleRate: _sampleRate),
          language: language);

  @override
  Future<void> cancel() async {
    _cancelled = true;
    final stop = _stopSignal;
    if (stop != null && !stop.isCompleted) stop.complete();
  }

  /// Grava até o fim da fala. Devolve o áudio, ou null se não houve fala
  /// (nesse caso nada é enviado, para poupar o limite gratuito).
  Future<Uint8List?> _record() async {
    final detector = shortAnswers
        ? SpeechEndDetector(
            sampleRate: _sampleRate,
            minSpeech: const Duration(milliseconds: 150),
            endSilence: const Duration(milliseconds: 1500),
          )
        : SpeechEndDetector(sampleRate: _sampleRate);
    final audio = BytesBuilder(copy: false);
    final stop = Completer<void>();
    _stopSignal = stop;

    final Stream<Uint8List> stream;
    try {
      stream = await _recorder.startStream(const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: _sampleRate,
        numChannels: 1,
        echoCancel: true,
        noiseSuppress: true,
        // Desligado: no silêncio, o ganho automático amplifica o ruído de
        // fundo, que passava a contar como fala (e o Whisper inventava frases).
        autoGain: false,
      ));
    } catch (_) {
      lastError = 'falha ao abrir o microfone';
      return null;
    }

    final sub = stream.listen(
      (chunk) {
        audio.add(chunk);
        final done = detector.add(chunk);
        voiceLevel.value = detector.lastLevel; // o círculo pulsa com a voz
        if (done && !stop.isCompleted) stop.complete();
      },
      onError: (_) {
        lastError = 'erro na gravação';
        if (!stop.isCompleted) stop.complete();
      },
      onDone: () {
        if (!stop.isCompleted) stop.complete();
      },
    );

    // Segurança: nunca grava além do máximo, mesmo se o áudio parar de chegar.
    await stop.future.timeout(
      detector.maxDuration + const Duration(seconds: 2),
      onTimeout: () {},
    );
    await sub.cancel();
    voiceLevel.value = 0;
    try {
      await _recorder.stop();
    } catch (_) {}
    _stopSignal = null;

    debugInfo = detector.stats;
    if (_cancelled) return null;
    if (!detector.heardSpeech) {
      lastError ??= 'sem fala detectada';
      return null;
    }
    return audio.takeBytes();
  }

  /// [language]: idioma fixo (ex.: 'en').
  Future<SttResult> _transcribe(Uint8List wav, {String? language}) async {
    // Limite do Groq acabou: não envia nada (cada tentativa gasta limite).
    if (GroqLimit.instance.active) {
      lastError = 'limite do Groq atingido';
      return SttResult.empty;
    }
    // Uma nova tentativa em caso de sobrecarga ou falha temporária.
    for (var attempt = 1; attempt <= 2; attempt++) {
      final request = http.MultipartRequest('POST', Uri.parse(_endpoint))
        ..headers['Authorization'] = 'Bearer $_apiKey'
        ..fields['model'] = _model
        ..fields['response_format'] = 'verbose_json'
        ..fields['temperature'] = '0'
        // Sem idioma fixo (identifica sozinho) e sem dica de estilo: nos
        // testes, os dois faziam o Whisper traduzir o português.
        ..files.add(
            http.MultipartFile.fromBytes('file', wav, filename: 'speech.wav'));
      if (language != null) request.fields['language'] = language;

      final http.Response response;
      try {
        response = await http.Response.fromStream(
            await _client.send(request).timeout(_requestTimeout));
      } on TimeoutException {
        lastError = 'tempo esgotado';
        continue;
      } catch (_) {
        lastError = 'falha de rede';
        continue;
      }

      if (response.statusCode == 200) {
        try {
          final data = jsonDecode(utf8.decode(response.bodyBytes))
              as Map<String, dynamic>;
          final result = sttResultFromWhisperJson(data);
          GroqLimit.instance.clear();
          lastError = result.transcript.isEmpty ? 'sem fala detectada' : null;
          return result;
        } catch (_) {
          lastError = 'resposta em formato inesperado';
          return SttResult.empty;
        }
      }

      lastError = 'HTTP ${response.statusCode}';
      if (response.statusCode == 429) {
        // Limite gratuito: esperar o tempo pedido, sem insistir.
        GroqLimit.instance.report(parseRetryAfter(
            response.headers['retry-after'], utf8.decode(response.bodyBytes)));
        break;
      }
      final temporary = response.statusCode >= 500;
      if (!temporary) break;
      await Future.delayed(const Duration(seconds: 1));
    }
    return SttResult.empty;
  }
}
