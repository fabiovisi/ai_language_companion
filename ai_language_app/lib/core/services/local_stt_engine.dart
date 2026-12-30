// Reconhecimento de fala no próprio aparelho (EXPERIMENTAL). No navegador não
// existe (stub); no celular usa o sherpa-onnx (local_stt_engine_native.dart).
export 'local_stt_engine_stub.dart'
    if (dart.library.io) 'local_stt_engine_native.dart';
