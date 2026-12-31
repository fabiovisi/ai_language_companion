import 'dart:async';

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
  LocalSttService({required SttService fallback, LocalSttModel? model})
      : _fallback = fallback,
        _model = model ?? productionSttModel,
        _recorder = fallback is WhisperSttService
            ? fallback
            : WhisperSttService();

  final SttService _fallback;
  final LocalSttModel _model;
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

  /// Carrega o modelo local antes da primeira fala (chamado ao abrir a aula).
  Future<void> warmUp() async {
    final engine = await LocalSttEngine.create();
    await engine?.warmUp(_model);
  }

  @override
  Future<SttResult> recognize({required String localeId}) async {
    final engine = await LocalSttEngine.create();
    if (engine == null || !engine.hasModel(_model)) {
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
    try {
      final r = await engine.recognize(_model, pcm);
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
