import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import '../../domain/models/session_config.dart';
import 'device_tts_service.dart';
import 'neural_tts_engine.dart';
import 'neural_voices.dart';
import 'tts_service.dart';
import 'voice_level.dart';

/// Voz neural gerada no próprio aparelho (sherpa-onnx), em teste.
///
/// Usa a voz neural do idioma quando o pacote dela está no aparelho; senão
/// (ou no navegador, ou se a geração falhar), usa a voz do sistema, como
/// antes. Fala frase a frase: enquanto uma toca, a seguinte é gerada.
class NeuralTtsService implements TtsService {
  NeuralTtsService({TtsService? fallback})
      : _fallback = fallback ?? DeviceTtsService();

  final TtsService _fallback;
  AudioPlayer? _player;
  NeuralTtsEngine? _engine;
  Future<void>? _init;
  bool _isSpeaking = false;
  // Muda a cada stop(): uma fala em andamento percebe e para.
  int _generation = 0;
  Completer<void>? _playing;
  String? _lastInfo;
  bool _lastWasFallback = true;

  @override
  bool get isSpeaking => _isSpeaking || _fallback.isSpeaking;

  @override
  String? get debugInfo => _lastWasFallback
      ? [?_lastInfo, ?_fallback.debugInfo].join(' · ').ifEmptyNull
      : _lastInfo;

  /// Carrega a voz do idioma antes da primeira fala (o primeiro uso de cada
  /// voz demora mais). Pode ser chamado ao abrir a aula.
  Future<void> warmUp(List<String> localeIds) async {
    await (_init ??= _initEngine());
    final engine = _engine;
    if (engine == null) return;
    for (final id in localeIds) {
      final voice = neuralVoiceFor(id);
      if (voice == null || !engine.hasVoice(voice)) continue;
      try {
        await engine.synthesize(voice, '.', 1.0);
      } catch (_) {}
    }
  }

  Future<void> _initEngine() async {
    if (kIsWeb) return;
    _engine = await NeuralTtsEngine.create();
  }

  @override
  Future<void> speak(
    String text, {
    required SpeechRate rate,
    required String localeId,
  }) async {
    if (text.trim().isEmpty) return;
    await (_init ??= _initEngine());
    final engine = _engine;
    final voice = neuralVoiceFor(localeId);
    if (engine == null || voice == null || !engine.hasVoice(voice)) {
      _lastWasFallback = true;
      _lastInfo = engine == null ? null : 'sem voz neural para $localeId';
      return _fallback.speak(text, rate: rate, localeId: localeId);
    }

    final generation = _generation;
    final sentences = splitSentences(text);
    _isSpeaking = true;
    try {
      Future<GeneratedSpeech> generate(String s) =>
          engine.synthesize(voice, s, neuralSpeed(rate) * voice.speedFactor);
      var next = generate(sentences.first);
      for (var i = 0; i < sentences.length; i++) {
        final speech = await next;
        if (generation != _generation) return; // parou no meio
        if (i == 0) {
          _lastWasFallback = false;
          _lastInfo = '${voice.name} (neural) · 1ª frase gerada em '
              '${(speech.took.inMilliseconds / 1000).toStringAsFixed(1)} s';
        }
        // Gera a próxima frase enquanto esta toca.
        if (i + 1 < sentences.length) next = generate(sentences[i + 1]);
        await _play(speech);
        if (generation != _generation) return;
      }
    } catch (e) {
      if (generation != _generation) return;
      _lastWasFallback = true;
      _lastInfo = 'voz neural falhou: $e';
      await _fallback.speak(text, rate: rate, localeId: localeId);
    } finally {
      _isSpeaking = false;
    }
  }

  // Os erros do tocador também chegam por eventos; sem quem os escute, viram
  // "Unhandled Exception". O erro já é tratado em speak().
  AudioPlayer _newPlayer() {
    final player = AudioPlayer();
    player.eventStream.listen((_) {}, onError: (Object _) {});
    return player;
  }

  Future<void> _play(GeneratedSpeech speech) async {
    final player = _player ??= _newPlayer();
    final done = Completer<void>();
    _playing = done;
    final sub = player.onPlayerComplete.listen((_) {
      if (!done.isCompleted) done.complete();
    });
    Timer? levelTimer;
    try {
      await player.play(DeviceFileSource(speech.path, mimeType: 'audio/wav'));
      // O círculo pulsa com o volume da voz: lê o volume de cada instante.
      final clock = Stopwatch()..start();
      levelTimer = Timer.periodic(envelopeHop, (_) {
        final i = clock.elapsedMilliseconds ~/ envelopeHop.inMilliseconds;
        voiceLevel.value =
            i < speech.envelope.length ? speech.envelope[i] : 0.0;
      });
      // Segurança: se o aviso de fim não chegar, não trava a aula.
      await done.future
          .timeout(speech.length + const Duration(seconds: 3), onTimeout: () {});
    } finally {
      levelTimer?.cancel();
      voiceLevel.value = 0;
      await sub.cancel();
      _playing = null;
    }
  }

  @override
  Future<void> stop() async {
    _generation++;
    final playing = _playing;
    if (playing != null && !playing.isCompleted) playing.complete();
    await _player?.stop();
    await _fallback.stop();
    _isSpeaking = false;
  }
}

extension on String {
  String? get ifEmptyNull => isEmpty ? null : this;
}
