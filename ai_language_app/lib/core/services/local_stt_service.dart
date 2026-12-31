import 'dart:async';
import 'dart:typed_data';

import 'local_stt_engine.dart';
import 'local_stt_models.dart';
import 'stt_service.dart';
import 'whisper_stt_service.dart';

/// Reconhece a fala no próprio aparelho (sem internet e sem limite de uso).
///
/// Grava com a mesma lógica do Whisper (fim da fala por silêncio) e decodifica
/// com o modelo local. Sem o modelo baixado, ou no navegador, entrega a escuta
/// ao [fallback] (Whisper do Groq ou o reconhecimento do navegador). Se o
/// modelo local falhar no meio, o áudio já gravado vai ao Groq, quando houver
/// chave, para não perder a fala.
class LocalSttService implements SttService {
  /// [repetition]: exercício de repetir frases (em inglês usa o modelo só de
  /// inglês, ver [repetitionModelFor]).
  LocalSttService(
      {required SttService fallback,
      LocalSttModel? model,
      this.repetition = false})
      : _fallback = fallback,
        _fixedModel = model,
        _recorder = fallback is WhisperSttService
            ? fallback
            : WhisperSttService();

  final SttService _fallback;
  // Modelo fixo (testes); sem ele, o do idioma da aula (sttModelFor).
  final LocalSttModel? _fixedModel;

  final bool repetition;

  // A última fala gravada e o modelo que a leu, para a segunda leitura.
  Uint8List? _lastPcm;
  LocalSttModel? _lastModel;

  // O modelo da fala: o fixo (testes), o do exercício (se estiver no
  // aparelho) ou o principal.
  LocalSttModel _modelFor(String localeId, LocalSttEngine? engine) {
    final fixed = _fixedModel;
    if (fixed != null) return fixed;
    if (repetition) {
      final model = repetitionModelFor(localeId);
      if (engine != null && engine.hasModel(model)) return model;
    }
    return sttModelFor(localeId);
  }

  /// Lê de novo a última fala com o modelo multilíngue, quando a primeira
  /// leitura foi com o modelo só de inglês. Serve para entender comandos em
  /// português no exercício ("próxima", "repetir"). Null se não der.
  Future<String?> multilingualRetry() async {
    final pcm = _lastPcm, used = _lastModel;
    if (pcm == null || used == null || used.multilingual) return null;
    final engine = await LocalSttEngine.create();
    final multilingual = sttModelFor('pt_BR');
    if (engine == null || !engine.hasModel(multilingual)) return null;
    try {
      final r = await engine.recognize(multilingual, pcm);
      final text = r.text.trim();
      return text.isEmpty ? null : text;
    } catch (_) {
      return null;
    }
  }
  final WhisperSttService _recorder;

  bool _usedLocal = false;
  String? _error;
  String? _info;

  @override
  String get engineName => _usedLocal ? 'No aparelho' : _fallback.engineName;

  @override
  String? get lastError => _usedLocal ? _error : _fallback.lastError;

  @override
  String? get debugInfo => _usedLocal ? _info : _fallback.debugInfo;

  /// Respostas curtas (palavras soltas): a gravação aceita uma fala mais
  /// curta e termina mais cedo (ver [WhisperSttService.shortAnswers]).
  set shortAnswers(bool value) {
    _recorder.shortAnswers = value;
    final fallback = _fallback;
    if (fallback is WhisperSttService) fallback.shortAnswers = value;
  }

  /// Carrega o modelo local antes da primeira fala (chamado ao abrir a aula).
  Future<void> warmUp({required String localeId}) async {
    final engine = await LocalSttEngine.create();
    if (engine == null) return;
    final model = _modelFor(localeId, engine);
    await engine.warmUp(model);
    // No exercício em inglês, também o multilíngue (segunda leitura dos
    // comandos em português).
    if (!model.multilingual) await engine.warmUp(sttModelFor(localeId));
  }

  @override
  Future<SttResult> recognize({required String localeId}) async {
    final engine = await LocalSttEngine.create();
    final model = _modelFor(localeId, engine);
    _lastPcm = null;
    _lastModel = null;
    if (engine == null || !engine.hasModel(model)) {
      _usedLocal = false;
      return _fallback.recognize(localeId: localeId);
    }
    _usedLocal = true;
    _error = null;
    _info = null;

    final pcm = await _recorder.recordPcm();
    _info = _recorder.debugInfo;
    if (pcm == null) {
      // O microfone não captou fala (nada foi enviado ao modelo).
      _error = 'microfone: ${_recorder.lastError ?? 'sem fala detectada'}';
      return SttResult.empty;
    }
    final audioSeconds = (pcm.length / 32000).toStringAsFixed(1).replaceAll('.', ',');
    _info = '${_info ?? ''} · áudio $audioSeconds s';
    _lastPcm = pcm;
    _lastModel = model;
    try {
      final r = await engine.recognize(model, pcm);
      final seconds = (r.took.inMilliseconds / 1000)
          .toStringAsFixed(1)
          .replaceAll('.', ',');
      final load = r.loaded > Duration.zero
          ? ' (+ ${(r.loaded.inMilliseconds / 1000).toStringAsFixed(1).replaceAll('.', ',')} s para carregar)'
          : '';
      _info = '${_info ?? ''} · Local $seconds s$load';
      if (r.text.isEmpty) {
        _error = 'o modelo local recebeu o áudio e não devolveu texto';
        return SttResult.empty;
      }
      // O modelo local não informa confiança: um valor fixo, acima do limiar.
      return SttResult(transcript: r.text, confidence: 0.9);
    } catch (e) {
      _error = 'reconhecimento local falhou: $e';
      if (WhisperSttService.isConfigured) {
        final cloud = await _recorder.transcribePcm(pcm,
            language: localeId.split('_').first.toLowerCase());
        _error = _recorder.lastError ?? _error;
        return cloud;
      }
      return SttResult.empty;
    }
  }

  @override
  Future<void> cancel() async {
    await _recorder.cancel();
    if (!identical(_recorder, _fallback)) await _fallback.cancel();
  }
}
