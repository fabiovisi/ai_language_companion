import 'package:flutter/material.dart';

import '../../app/brand.dart';
import '../../core/services/local_stt_engine.dart';
import '../../core/services/local_stt_models.dart';
import '../../core/storage/settings_controller.dart';

// Download em andamento: progresso de 0 a 1. Fora da tela, para o download
// seguir se o usuário sair das Configurações.
ValueNotifier<double>? _download;

/// Reconhecimento de fala no aparelho: liga e desliga, baixar e apagar o
/// modelo. Só no celular (no navegador não existe).
class SttModelSection extends StatefulWidget {
  const SttModelSection({super.key});

  @override
  State<SttModelSection> createState() => _SttModelSectionState();
}

class _SttModelSectionState extends State<SttModelSection> {
  LocalSttEngine? _engine;
  bool _loaded = false;
  final _model = productionSttModel;

  @override
  void initState() {
    super.initState();
    LocalSttEngine.create().then((engine) {
      if (mounted) {
        setState(() {
          _engine = engine;
          _loaded = true;
        });
      }
    });
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _downloadModel() async {
    final engine = _engine;
    if (engine == null || _download != null) return;
    final progress = ValueNotifier<double>(0);
    setState(() => _download = progress);
    try {
      await engine.download(_model, onProgress: (p) => progress.value = p);
      _show('Modelo de reconhecimento instalado.');
    } catch (e) {
      _show('Não foi possível baixar o modelo: $e');
    } finally {
      _download = null;
      if (mounted) setState(() {});
    }
  }

  Future<void> _deleteModel() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Apagar o modelo de reconhecimento?'),
        content: const Text('A aula volta a usar a nuvem para reconhecer a '
            'fala, que tem limite diário. Você pode baixar o modelo de novo '
            'depois.'),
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
    await _engine?.delete(_model);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final engine = _engine;
    final progress = _download;
    final installed = engine?.hasModel(_model) ?? false;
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
          ValueListenableBuilder(
            valueListenable: appSettings,
            builder: (context, s, _) => SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(
                  horizontal: Space.l, vertical: Space.xs),
              title: Text('Reconhecer a fala no aparelho',
                  style: AppText.subtitle.copyWith(fontSize: 15)),
              subtitle: const Text(
                  'Sem internet e sem limite de uso. Funciona nos cinco '
                  'idiomas do app. Sem o modelo baixado, usa a nuvem.',
                  style: AppText.caption),
              value: s.localStt,
              onChanged: (v) =>
                  appSettings.update((c) => c.copyWith(localStt: v)),
            ),
          ),
          const Divider(indent: Space.l, endIndent: Space.l, height: 1),
          if (!_loaded)
            const Padding(
              padding: EdgeInsets.all(Space.l),
              child: Text('Carregando...', style: AppText.caption),
            )
          else if (engine == null)
            const Padding(
              padding: EdgeInsets.all(Space.l),
              child: Text('Indisponível neste aparelho.',
                  style: AppText.caption),
            )
          else if (progress != null)
            ValueListenableBuilder<double>(
              valueListenable: progress,
              builder: (context, p, _) => Padding(
                padding: const EdgeInsets.all(Space.l),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        'Baixando ${(p * 100).round()}% de ${_model.sizeMb} MB',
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
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: Space.l, vertical: Space.xs),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Parakeet TDT v3',
                            style: AppText.subtitle.copyWith(fontSize: 15)),
                        const SizedBox(height: 2),
                        Text(
                          installed
                              ? 'Instalado'
                              : 'Não baixado · ${_model.sizeMb} MB',
                          style: AppText.caption.copyWith(
                              color: installed ? AppColors.listening : null),
                        ),
                      ],
                    ),
                  ),
                  if (installed)
                    IconButton(
                      tooltip: 'Apagar',
                      icon: const Icon(Icons.delete_outline_rounded,
                          color: AppColors.textMuted),
                      onPressed: _deleteModel,
                    )
                  else
                    IconButton(
                      tooltip: 'Baixar',
                      icon: const Icon(Icons.download_rounded,
                          color: AppColors.primary, size: 28),
                      onPressed: _downloadModel,
                    ),
                ],
              ),
            ),
          const SizedBox(height: Space.xs),
        ],
      ),
    );
  }
}
