import 'package:flutter/material.dart';

import '../../app/brand.dart';
import '../../core/services/neural_tts_engine.dart';
import '../../core/services/neural_tts_service.dart';
import '../../core/services/neural_voices.dart';
import '../../domain/models/session_config.dart';

// Downloads em andamento, por voz: progresso de 0 a 1, ou null ao instalar.
// Fora da tela, para o download seguir se o usuário sair das Configurações.
final _downloads = <String, ValueNotifier<double?>>{};

/// Vozes naturais (neurais): baixar, ouvir e apagar. Só no celular.
class VoicesSection extends StatefulWidget {
  const VoicesSection({super.key});

  @override
  State<VoicesSection> createState() => _VoicesSectionState();
}

class _VoicesSectionState extends State<VoicesSection> {
  NeuralTtsEngine? _engine;
  bool _loaded = false;
  final _player = NeuralTtsService();
  String? _playing; // voz tocando a amostra

  @override
  void initState() {
    super.initState();
    NeuralTtsEngine.create().then((engine) {
      if (mounted) {
        setState(() {
          _engine = engine;
          _loaded = true;
        });
      }
    });
  }

  @override
  void dispose() {
    _player.stop().catchError((_) {}); // parar a amostra ao sair da tela
    super.dispose();
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _download(NeuralVoice voice) async {
    final engine = _engine;
    if (engine == null || _downloads.containsKey(voice.folder)) return;
    final progress = ValueNotifier<double?>(0);
    setState(() => _downloads[voice.folder] = progress);
    try {
      await engine.download(voice,
          onProgress: (p) => progress.value = p,
          onInstalling: () => progress.value = null);
      _show('Voz ${voice.name} instalada.');
    } catch (e) {
      _show('Não foi possível baixar a voz ${voice.name}: $e');
    } finally {
      _downloads.remove(voice.folder);
      if (mounted) setState(() {});
    }
  }

  Future<void> _delete(NeuralVoice voice) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Apagar a voz ${voice.name}?'),
        content: Text('A aula volta a usar a voz do sistema em '
            '${voice.language}. Você pode baixar a voz de novo depois.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Apagar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _player.stop();
    await _engine?.delete(voice);
    if (mounted) setState(() {});
  }

  Future<void> _listen(NeuralVoice voice) async {
    if (_playing != null) {
      await _player.stop();
      if (mounted) setState(() => _playing = null);
      return;
    }
    setState(() => _playing = voice.folder);
    await _player.speak(voice.sample,
        rate: SpeechRate.normal, localeId: voice.localeId);
    if (mounted) setState(() => _playing = null);
  }

  @override
  Widget build(BuildContext context) {
    final engine = _engine;
    return Container(
      margin: const EdgeInsets.only(bottom: Space.s),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(Radii.m),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.s),
            child: Text(
              'Vozes mais naturais, geradas no próprio aparelho, sem '
              'internet. Sem a voz baixada, a aula usa a voz do sistema.',
              style: AppText.caption,
            ),
          ),
          if (!_loaded)
            const Padding(
              padding: EdgeInsets.all(Space.l),
              child: Text('Carregando...', style: AppText.caption),
            )
          else if (engine == null)
            const Padding(
              padding: EdgeInsets.all(Space.l),
              child: Text('Vozes naturais indisponíveis neste aparelho.',
                  style: AppText.caption),
            )
          else
            for (var i = 0; i < neuralVoices.length; i++) ...[
              if (i > 0)
                const Divider(indent: Space.l, endIndent: Space.l),
              _voiceTile(engine, neuralVoices[i]),
            ],
          const SizedBox(height: Space.s),
        ],
      ),
    );
  }

  Widget _icon() => Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(Radii.s + 2),
        ),
        child: const Icon(Icons.record_voice_over_rounded,
            color: AppColors.primary, size: 22),
      );

  Widget _voiceTile(NeuralTtsEngine engine, NeuralVoice voice) {
    final progress = _downloads[voice.folder];
    if (progress != null) {
      return ValueListenableBuilder<double?>(
        valueListenable: progress,
        builder: (context, p, _) => Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: Space.l, vertical: Space.s),
          child: Row(
            children: [
              _icon(),
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${voice.language} · ${voice.name}',
                        style: AppText.subtitle.copyWith(fontSize: 15)),
                    const SizedBox(height: 2),
                    Text(
                        p == null
                            ? 'Instalando...'
                            : 'Baixando ${(p * 100).round()}% de ${voice.sizeMb} MB',
                        style: AppText.caption),
                    const SizedBox(height: Space.s),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(Radii.pill),
                      child: LinearProgressIndicator(
                        value: p,
                        minHeight: 5,
                        backgroundColor: AppColors.surfaceHigh,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    final status = engine.statusOf(voice);
    final installed = status != VoiceStatus.missing;
    final outdated = status == VoiceStatus.outdated;
    final playing = _playing == voice.folder;
    return Padding(
      padding:
          const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.xs),
      child: Row(
        children: [
          _icon(),
          const SizedBox(width: Space.m),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${voice.language} · ${voice.name}',
                    style: AppText.subtitle.copyWith(fontSize: 15)),
                const SizedBox(height: 2),
                Text(
                  outdated
                      ? 'Atualização disponível · ${voice.sizeMb} MB'
                      : installed
                          ? 'Instalada'
                          : 'Não baixada · ${voice.sizeMb} MB',
                  style: AppText.caption.copyWith(
                      color: outdated
                          ? AppColors.processing
                          : installed
                              ? AppColors.listening
                              : null),
                ),
              ],
            ),
          ),
          if (outdated)
            IconButton(
              tooltip: 'Atualizar',
              icon: const Icon(Icons.system_update_alt_rounded,
                  color: AppColors.processing, size: 28),
              onPressed: () => _download(voice),
            ),
          if (installed) ...[
            IconButton(
              tooltip: playing ? 'Parar' : 'Ouvir',
              icon: Icon(
                  playing ? Icons.stop_circle_rounded : Icons.play_circle_rounded,
                  color: AppColors.primary,
                  size: 30),
              onPressed: () => _listen(voice),
            ),
            IconButton(
              tooltip: 'Apagar',
              icon: const Icon(Icons.delete_outline_rounded,
                  color: AppColors.textMuted),
              onPressed: () => _delete(voice),
            ),
          ] else
            IconButton(
              tooltip: 'Baixar',
              icon: const Icon(Icons.download_rounded,
                  color: AppColors.primary, size: 28),
              onPressed: () => _download(voice),
            ),
        ],
      ),
    );
  }
}
