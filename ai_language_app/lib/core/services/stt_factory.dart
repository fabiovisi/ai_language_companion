import '../storage/settings_controller.dart';
import 'device_stt_service.dart';
import 'local_stt_service.dart';
import 'stt_service.dart';
import 'whisper_stt_service.dart';

/// O reconhecimento de fala da aula: no aparelho (se ligado nas Configurações
/// e com o modelo baixado) ou na nuvem. Sem chave do Groq, o navegador usa o
/// reconhecimento dele.
SttService createSttService() {
  final SttService cloud = WhisperSttService.isConfigured
      ? WhisperSttService()
      : DeviceSttService();
  return appSettings.value.localStt ? LocalSttService(fallback: cloud) : cloud;
}
