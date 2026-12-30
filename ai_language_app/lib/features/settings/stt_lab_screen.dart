import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/brand.dart';
import '../../core/services/groq_limit.dart';
import '../../core/services/local_stt_engine.dart';
import '../../core/services/local_stt_models.dart';
import '../../domain/models/language_locale.dart';
import '../../core/services/whisper_stt_service.dart';
import '../common/app_screen.dart';
import '../common/option_widgets.dart';
import '../common/primary_button.dart';

/// Teste (EXPERIMENTAL) do reconhecimento de fala no próprio aparelho.
///
/// Grava uma fala e a reconhece com cada modelo local instalado e, se houver
/// chave e limite, com o Whisper do Groq, para comparar texto e tempo. Serve
/// para decidir se dá para abandonar o limite da nuvem.
class SttLabScreen extends StatefulWidget {
  const SttLabScreen({super.key});

  @override
  State<SttLabScreen> createState() => _SttLabScreenState();
}

/// Uma linha do resultado: quem reconheceu, o texto e o tempo.
class _Line {
  final String who;
  final String text;
  final String time;
  final bool error;
  const _Line(this.who, this.text, this.time, {this.error = false});
}

class _Run {
  final String audio;
  final List<_Line> lines;
  const _Run(this.audio, this.lines);
}

class _SttLabScreenState extends State<SttLabScreen> {
  static const _suggestions = [
    'Yesterday I go to the supermarket.',
    'I am agree with you.',
    'She don\'t like coffee in the morning.',
    'I have twenty five years old.',
  ];

  final _recorder = WhisperSttService();
  LocalSttEngine? _engine;
  bool _loaded = false;
  bool _busy = false;
  String? _status;
  String _language = supportedLanguages.first;
  final _runs = <_Run>[];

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

  @override
  void dispose() {
    _recorder.cancel();
    super.dispose();
  }

  String get _languageCode => localeIdFor(_language).split('_').first;

  // Os modelos só de inglês não entram no teste de outros idiomas.
  bool _usable(LocalSttModel m) =>
      m.multilingual || _languageCode == 'en';

  List<LocalSttModel> get _installed {
    final engine = _engine;
    if (engine == null) return const [];
    return [
      for (final m in localSttModels)
        if (engine.hasModel(m) && _usable(m)) m,
    ];
  }

  String _seconds(Duration d) =>
      '${(d.inMilliseconds / 1000).toStringAsFixed(1).replaceAll('.', ',')} s';

  Future<void> _record() async {
    final engine = _engine;
    if (engine == null || _busy) return;
    setState(() {
      _busy = true;
      _status = 'Fale agora. Eu paro quando você ficar em silêncio.';
    });
    try {
      final pcm = await _recorder.recordPcm();
      if (!mounted) return;
      if (pcm == null) {
        setState(() => _status =
            'Não ouvi fala (${_recorder.lastError ?? 'sem fala detectada'}).');
        return;
      }
      final audio = Duration(milliseconds: pcm.length ~/ 32); // 16 kHz, 16 bits
      final lines = <_Line>[];

      // Groq (referência), se houver chave e limite.
      if (WhisperSttService.isConfigured && !GroqLimit.instance.active) {
        setState(() => _status = 'Reconhecendo com o Groq...');
        final watch = Stopwatch()..start();
        final r = await _recorder.transcribePcm(pcm, language: _languageCode);
        lines.add(_Line(
          'Groq Whisper (nuvem)',
          r.transcript.isEmpty
              ? '(vazio: ${_recorder.lastError ?? 'sem texto'})'
              : r.transcript,
          _seconds(watch.elapsed),
          error: r.transcript.isEmpty,
        ));
      } else {
        lines.add(const _Line('Groq Whisper (nuvem)',
            '(indisponível: sem chave ou limite atingido)', '',
            error: true));
      }

      // Cada modelo local, um de cada vez (para não estourar a memória).
      for (final model in _installed) {
        if (!mounted) return;
        setState(() => _status = 'Reconhecendo com ${model.name}...');
        try {
          final r = await engine.recognize(model, pcm);
          final load = r.loaded > Duration.zero
              ? ' (+ ${_seconds(r.loaded)} para carregar)'
              : '';
          lines.add(_Line(model.name, r.text.isEmpty ? '(vazio)' : r.text,
              '${_seconds(r.took)}$load',
              error: r.text.isEmpty));
        } catch (e) {
          lines.add(_Line(model.name, 'erro: $e', '', error: true));
        }
      }
      if (!mounted) return;
      setState(() {
        _runs.insert(0, _Run(_seconds(audio), lines));
        _status = null;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _card(List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: Space.s),
        padding: const EdgeInsets.all(Space.l),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(Radii.m),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final engine = _engine;
    final installed = _installed;
    return AppScreen(
      caption: 'Experimental',
      title: 'Reconhecimento local',
      showBack: true,
      bottom: PrimaryButton(
        label: _busy ? 'Aguarde...' : 'Gravar e comparar',
        icon: Icons.mic_rounded,
        onPressed: engine == null || _busy ? null : _record,
      ),
      children: [
        _card([
          const Text(
            'Compara o reconhecimento no próprio tablet (sem internet e sem '
            'limite) com o Whisper do Groq, na mesma fala. Diga frases com '
            'erros de propósito: um bom reconhecimento mantém o erro.',
            style: AppText.caption,
          ),
          const SizedBox(height: Space.m),
          if (_languageCode == 'en')
            for (final s in _suggestions)
            Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text('• $s', style: AppText.body),
              ),
        ]),
        const SectionLabel('Idioma do teste'),
        Wrap(
          spacing: Space.s,
          children: [
            for (final l in supportedLanguages)
              ChoiceChip(
                label: Text(l),
                selected: l == _language,
                onSelected: _busy ? null : (_) => setState(() => _language = l),
              ),
          ],
        ),
        const SectionLabel('Modelos instalados'),
        if (!_loaded)
          const Text('Carregando...', style: AppText.caption)
        else if (engine == null)
          const Text('Indisponível neste aparelho.', style: AppText.caption)
        else
          _card([
            for (final m in localSttModels)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Icon(
                      engine.hasModel(m)
                          ? Icons.check_circle_rounded
                          : Icons.circle_outlined,
                      size: 18,
                      color: engine.hasModel(m)
                          ? AppColors.listening
                          : AppColors.textFaint,
                    ),
                    const SizedBox(width: Space.s),
                    Expanded(
                      child: Text('${m.name} · ${m.note}',
                          style: AppText.body.copyWith(
                              color: engine.hasModel(m)
                                  ? null
                                  : AppColors.textFaint)),
                    ),
                  ],
                ),
              ),
            if (installed.isEmpty) ...[
              const SizedBox(height: Space.s),
              const Text(
                'Nenhum modelo no aparelho. Eles são copiados à mão, pelo '
                'computador, para a pasta stt_models.',
                style: AppText.caption,
              ),
            ],
          ]),
        if (_status != null) ...[
          const SizedBox(height: Space.s),
          Text(_status!, style: AppText.caption),
        ],
        if (_runs.isNotEmpty) const SectionLabel('Resultados'),
        for (final run in _runs)
          _card([
            Text('Fala de ${run.audio}', style: AppText.caption),
            const SizedBox(height: Space.s),
            for (final line in run.lines) ...[
              Text(line.who,
                  style: AppText.label.copyWith(
                      color: AppColors.primary, fontWeight: FontWeight.w700)),
              Text(line.text,
                  style: AppText.body.copyWith(
                      color: line.error ? AppColors.textMuted : null)),
              if (line.time.isNotEmpty)
                Text(line.time, style: AppText.caption),
              const SizedBox(height: Space.s),
            ],
          ]),
      ],
    );
  }
}
