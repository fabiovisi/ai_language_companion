import 'package:flutter/material.dart';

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
    _player.stop();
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
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                'Vozes mais naturais, geradas no próprio aparelho, sem '
                'internet. Sem a voz baixada, a aula usa a voz do sistema.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ),
            if (!_loaded)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Carregando...'),
              )
            else if (engine == null)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Vozes naturais indisponíveis neste aparelho.'),
              )
            else
              for (final voice in neuralVoices) _voiceTile(engine, voice),
          ],
        ),
      ),
    );
  }

  Widget _voiceTile(NeuralTtsEngine engine, NeuralVoice voice) {
    final progress = _downloads[voice.folder];
    if (progress != null) {
      return ValueListenableBuilder<double?>(
        valueListenable: progress,
        builder: (context, p, _) => ListTile(
          title: Text('${voice.language} · ${voice.name}'),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(p == null
                  ? 'Instalando...'
                  : 'Baixando ${(p * 100).round()}% de ${voice.sizeMb} MB'),
              const SizedBox(height: 4),
              LinearProgressIndicator(value: p),
            ],
          ),
        ),
      );
    }
    final installed = engine.hasVoice(voice);
    final playing = _playing == voice.folder;
    return ListTile(
      title: Text('${voice.language} · ${voice.name}'),
      subtitle: Text(installed ? 'Instalada' : 'Não baixada · ${voice.sizeMb} MB'),
      trailing: installed
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: playing ? 'Parar' : 'Ouvir',
                  icon: Icon(playing ? Icons.stop : Icons.play_arrow),
                  onPressed: () => _listen(voice),
                ),
                IconButton(
                  tooltip: 'Apagar',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _delete(voice),
                ),
              ],
            )
          : IconButton(
              tooltip: 'Baixar',
              icon: const Icon(Icons.download),
              onPressed: () => _download(voice),
            ),
    );
  }
}
