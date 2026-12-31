import '../storage/settings_controller.dart';
import 'device_stt_service.dart';
import 'local_stt_models.dart';
import 'local_stt_service.dart';
import 'stt_service.dart';
import 'whisper_stt_service.dart';

/// O reconhecimento de fala da aula: no aparelho (se ligado nas Configurações
/// e com o modelo baixado) ou na nuvem. Sem chave do Groq, o navegador usa o
/// reconhecimento dele.
///
/// [repetition]: exercício de repetir frases (ver [repetitionModelFor]).
SttService createSttService({bool repetition = false}) {
  final SttService cloud = WhisperSttService.isConfigured
      ? WhisperSttService()
      : DeviceSttService();
  return appSettings.value.localStt
      ? LocalSttService(fallback: cloud, repetition: repetition)
      : cloud;
}
