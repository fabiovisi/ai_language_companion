import 'package:flutter/material.dart';

import '../../app/brand.dart';
import '../../core/services/neural_tts_engine.dart';
import '../../core/services/neural_voices.dart';

/// Aviso na tela inicial quando faltam vozes naturais no aparelho, ou quando
/// uma delas tem versão nova. Sem a voz, a aula usa a voz do sistema, que é
/// robótica (acontece, por exemplo, depois de desinstalar o app).
///
/// Só aparece no celular (no navegador não há vozes neurais). Pode ser
/// dispensado até a próxima vez que o app abrir.
class VoicesAlert extends StatefulWidget {
  /// Abre as Configurações, onde as vozes são baixadas.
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

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final engine = await NeuralTtsEngine.create();
    if (engine == null || !mounted) return;
    final attention = voicesNeedingAttention(engine.statusOf);
    setState(() {
      _missing = [
        for (final v in attention)
          if (engine.statusOf(v) == VoiceStatus.missing) v,
      ];
      _outdated = [
        for (final v in attention)
          if (engine.statusOf(v) == VoiceStatus.outdated) v,
      ];
    });
  }

  String get _message {
    final names = (_missing.isNotEmpty ? _missing : _outdated)
        .map((v) => '${v.language} (${v.name})')
        .join(' e ');
    return _missing.isNotEmpty
        ? 'Faltam vozes naturais: $names. Sem elas, a aula usa a voz '
            'robótica do sistema.'
        : 'Há uma versão nova das vozes: $names.';
  }

  @override
  Widget build(BuildContext context) {
    if (VoicesAlert.dismissed || (_missing.isEmpty && _outdated.isEmpty)) {
      return const SizedBox.shrink();
    }
    final missing = _missing.isNotEmpty;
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
            const Icon(Icons.record_voice_over_rounded, color: color),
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
                    child: Text(missing ? 'Baixar agora' : 'Atualizar agora'),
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
