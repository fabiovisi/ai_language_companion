import 'package:flutter/material.dart';

import '../../app/brand.dart';
import '../../core/services/local_stt_engine.dart';
import '../../core/services/local_stt_models.dart';
import '../../core/storage/settings_controller.dart';
import '../../domain/models/language_locale.dart';

// Downloads em andamento, por modelo: progresso de 0 a 1. Fora da tela, para o
// download seguir se o usuário sair das Configurações.
final _downloads = <String, ValueNotifier<double>>{};

/// Reconhecimento de fala no aparelho: liga e desliga, baixar e apagar os
/// modelos. Só no celular (no navegador não existe).
///
/// O principal (multilíngue) serve à conversa. Em inglês há também o do
/// exercício "Repetir frases", só de inglês, que reconhece melhor a repetição.
class SttModelSection extends StatefulWidget {
  const SttModelSection({super.key});

  @override
  State<SttModelSection> createState() => _SttModelSectionState();
}

class _SttModelSectionState extends State<SttModelSection> {
  LocalSttEngine? _engine;
  bool _loaded = false;

  // Os modelos do idioma da aula, com o que cada um faz (mudam se o aluno
  // trocar o idioma).
  List<({LocalSttModel model, String role})> get _models {
    final locale = localeIdFor(appSettings.value.targetLanguage);
    final main = sttModelFor(locale);
    final repetition = repetitionModelFor(locale);
    return [
      (model: main, role: 'Conversa e comandos, nos cinco idiomas'),
      if (repetition.id != main.id)
        (model: repetition, role: 'Repetir frases em inglês (leve, só inglês)'),
    ];
  }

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

  Future<void> _download(LocalSttModel model) async {
    final engine = _engine;
    if (engine == null || _downloads.containsKey(model.folder)) return;
    final progress = ValueNotifier<double>(0);
    setState(() => _downloads[model.folder] = progress);
    try {
      await engine.download(model, onProgress: (p) => progress.value = p);
      _show('Modelo ${model.name} instalado.');
    } catch (e) {
      _show('Não foi possível baixar o modelo: $e');
    } finally {
      _downloads.remove(model.folder);
      if (mounted) setState(() {});
    }
  }

  Future<void> _delete(LocalSttModel model) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Apagar o modelo ${model.name}?'),
        content: const Text('Sem ele, o app usa outro modelo ou a nuvem, que '
            'tem limite diário. Você pode baixar o modelo de novo depois.'),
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
    await _engine?.delete(model);
    if (mounted) setState(() {});
  }

  Widget _tile(LocalSttEngine engine, LocalSttModel model, String role) {
    final progress = _downloads[model.folder];
    if (progress != null) {
      return ValueListenableBuilder<double>(
        valueListenable: progress,
        builder: (context, p, _) => Padding(
          padding: const EdgeInsets.all(Space.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(model.name, style: AppText.subtitle.copyWith(fontSize: 15)),
              const SizedBox(height: 2),
              Text('Baixando ${(p * 100).round()}% de ${model.sizeMb} MB',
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
      );
    }
    final installed = engine.hasModel(model);
    return Padding(
      padding:
          const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.xs),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(model.name,
                    style: AppText.subtitle.copyWith(fontSize: 15)),
                const SizedBox(height: 2),
                Text(role, style: AppText.caption),
                Text(
                  installed ? 'Instalado' : 'Não baixado · ${model.sizeMb} MB',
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
              onPressed: () => _delete(model),
            )
          else if (model.downloadBase != null)
            IconButton(
              tooltip: 'Baixar',
              icon: const Icon(Icons.download_rounded,
                  color: AppColors.primary, size: 28),
              onPressed: () => _download(model),
            ),
        ],
      ),
    );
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
      child: ValueListenableBuilder(
        valueListenable: appSettings,
        builder: (context, s, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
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
            else
              for (final (:model, :role) in _models)
                _tile(engine, model, role),
            const SizedBox(height: Space.xs),
          ],
        ),
      ),
    );
  }
}
