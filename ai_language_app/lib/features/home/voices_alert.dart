import 'package:flutter/material.dart';

import '../../app/brand.dart';
import '../../core/services/local_stt_engine.dart';
import '../../core/services/local_stt_models.dart';
import '../../core/services/neural_tts_engine.dart';
import '../../core/services/neural_voices.dart';
import '../../core/storage/settings_controller.dart';
import '../../domain/models/language_locale.dart';

/// Aviso na tela inicial quando faltam arquivos que o app baixa no aparelho:
/// as vozes naturais (ou uma versão nova delas) e o modelo de reconhecimento
/// de fala. Sem as vozes, a aula usa a voz robótica do sistema; sem o modelo,
/// a fala vai à nuvem, que tem limite diário. Acontece, por exemplo, depois de
/// desinstalar o app.
///
/// Só aparece no celular (no navegador não há nada disso). Pode ser
/// dispensado até a próxima vez que o app abrir.
class VoicesAlert extends StatefulWidget {
  /// Abre as Configurações, onde tudo é baixado.
  final VoidCallback onOpenSettings;
  const VoicesAlert({super.key, required this.onOpenSettings});

  /// Dispensado nesta abertura do app (volta ao reabrir).
  static bool dismissed = false;

  @override
  State<VoicesAlert> createState() => _VoicesAlertState();
}

class _VoicesAlertState extends State<VoicesAlert> {
  List<NeuralVoice> _missing = const [];
  List<NeuralVoice> _outdated = const [];
  bool _sttMissing = false;

  // O modelo de reconhecimento do idioma da aula.
  LocalSttModel get _sttModel =>
      sttModelFor(localeIdFor(appSettings.value.targetLanguage));

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final tts = await NeuralTtsEngine.create();
    final stt = await LocalSttEngine.create();
    if (!mounted) return;
    setState(() {
      if (tts != null) {
        final attention = voicesNeedingAttention(tts.statusOf);
        _missing = [
          for (final v in attention)
            if (tts.statusOf(v) == VoiceStatus.missing) v,
        ];
        _outdated = [
          for (final v in attention)
            if (tts.statusOf(v) == VoiceStatus.outdated) v,
        ];
      }
      _sttMissing = stt != null &&
          appSettings.value.localStt &&
          !stt.hasModel(_sttModel);
    });
  }

  bool get _hasMissing => _missing.isNotEmpty || _sttMissing;

  String get _message {
    String names(List<NeuralVoice> voices) =>
        voices.map((v) => '${v.language} (${v.name})').join(' e ');
    final parts = <String>[
      if (_missing.isNotEmpty)
        'Faltam vozes naturais: ${names(_missing)}. Sem elas, a aula usa a '
            'voz robótica do sistema.',
      if (_sttMissing)
        'Falta o modelo de reconhecimento de fala '
            '(${_sttModel.sizeMb} MB). Sem ele, a fala vai à nuvem, '
            'que tem limite diário.',
      if (_missing.isEmpty && _outdated.isNotEmpty)
        'Há uma versão nova das vozes: ${names(_outdated)}.',
    ];
    return parts.join(' ');
  }

  @override
  Widget build(BuildContext context) {
    if (VoicesAlert.dismissed ||
        (!_hasMissing && _outdated.isEmpty)) {
      return const SizedBox.shrink();
    }
    const color = AppColors.processing;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.m),
      child: Container(
        padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.s, Space.m),
        decoration: BoxDecoration(
          color: Color.alphaBlend(
              color.withValues(alpha: 0.12), AppColors.surface),
          borderRadius: BorderRadius.circular(Radii.m),
          border: Border.all(color: color.withValues(alpha: 0.6)),
        ),
        child: Row(
          children: [
            const Icon(Icons.download_for_offline_rounded, color: color),
            const SizedBox(width: Space.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_message, style: AppText.body),
                  const SizedBox(height: Space.xs),
                  TextButton(
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 32),
                      alignment: Alignment.centerLeft,
                    ),
                    onPressed: widget.onOpenSettings,
                    child:
                        Text(_hasMissing ? 'Baixar agora' : 'Atualizar agora'),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Dispensar',
              icon:
                  const Icon(Icons.close_rounded, color: AppColors.textMuted),
              onPressed: () => setState(() => VoicesAlert.dismissed = true),
            ),
          ],
        ),
      ),
    );
  }
}
