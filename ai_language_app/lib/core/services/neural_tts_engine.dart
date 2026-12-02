// Gerador das vozes neurais. No navegador não existe (stub); no celular usa o
// sherpa-onnx (ver neural_tts_engine_native.dart).
export 'neural_tts_engine_stub.dart'
    if (dart.library.io) 'neural_tts_engine_native.dart';
