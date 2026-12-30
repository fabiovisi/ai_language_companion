import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/drive_mode/drive_mode_provider.dart';
import '../../core/storage/memory_store.dart';
import '../../core/storage/settings_controller.dart';
import '../../domain/models/app_settings.dart';
import '../../domain/models/cefr_level_labels.dart';
import '../../domain/models/language_locale.dart';
import '../../domain/models/session_config.dart';
import '../../domain/models/student_profile.dart';
import '../../app/brand.dart';
import '../../app/router.dart';
import '../common/app_screen.dart';
import '../common/brand_mark.dart';
import '../common/option_widgets.dart';
import 'stt_model_section.dart';
import 'voices_section.dart';

/// O que o app lembra sobre o aluno no idioma, e o botão para apagar.
class _MemorySection extends StatefulWidget {
  final String language;
  const _MemorySection({super.key, required this.language});

  @override
  State<_MemorySection> createState() => _MemorySectionState();
}

class _MemorySectionState extends State<_MemorySection> {
  String? _memory;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    studentMemory.load(widget.language).then((memory) {
      if (mounted) {
        setState(() {
          _memory = memory;
          _loaded = true;
        });
      }
    });
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Apagar memória?'),
        content: Text(
          'O app vai esquecer o que sabe sobre você nas aulas de '
          '${widget.language}. Isso não pode ser desfeito.',
        ),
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
    await studentMemory.clear(widget.language);
    if (mounted) setState(() => _memory = null); // atualiza na hora
  }

  @override
  Widget build(BuildContext context) {
    final memory = _memory;
    final empty = memory == null || memory.trim().isEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: Space.s),
      padding: const EdgeInsets.all(Space.l),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(Radii.m),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(Radii.s + 2),
                ),
                child: const Icon(
                  Icons.auto_stories_rounded,
                  color: AppColors.primary,
                  size: 22,
                ),
              ),
              const SizedBox(width: Space.m),
              Expanded(
                child: Text(
                  'O que o app lembra sobre você',
                  style: AppText.subtitle.copyWith(fontSize: 15),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.m),
          Text(
            !_loaded
                ? 'Carregando...'
                : empty
                ? 'Nada guardado ainda sobre ${widget.language}. A memória '
                      'é criada durante as aulas.'
                : memory,
            style: AppText.body.copyWith(
              color: empty ? AppColors.textMuted : AppColors.text,
              fontStyle: empty ? FontStyle.italic : FontStyle.normal,
            ),
          ),
          const SizedBox(height: Space.m),
          const Text(
            'Fica no aparelho e é enviada à IA a cada aula, para '
            'personalizar a conversa.',
            style: AppText.caption,
          ),
          if (!empty)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('Apagar memória'),
                onPressed: _confirmClear,
              ),
            ),
        ],
      ),
    );
  }
}

/// Uma opção de modo: contínuo, ou intervalado com o tempo em segundos.
typedef _Pace = ({SessionMode mode, int seconds});

/// Configurações que quase não mudam entre uma aula e outra.
/// Cada mudança é guardada no aparelho.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  /// Modo da sessão com o intervalo (ex.: "Intervalado · 1 min").
  static String paceLabel(SessionMode mode, int seconds) =>
      mode == SessionMode.continuous
      ? 'Contínuo'
      : 'Intervalado · ${intervalLabel(seconds)}';

  // Opções de modo: contínuo e os intervalos do modo intervalado.
  static final List<_Pace> _paces = [
    (mode: SessionMode.continuous, seconds: 0),
    for (final s in spacedIntervalOptions)
      (mode: SessionMode.spaced, seconds: s),
  ];

  static String _paceDescription(_Pace p) => p.mode == SessionMode.continuous
      ? 'A próxima pergunta vem 2 s depois do comentário da IA'
      : 'A IA espera ${intervalLabel(p.seconds)} antes da próxima pergunta. '
            'Diga "continuar" para seguir antes';

  static String rigorLabel(CorrectionRigor r) => switch (r) {
    CorrectionRigor.relaxed => 'Relaxado',
    CorrectionRigor.balanced => 'Equilibrado',
    CorrectionRigor.strict => 'Rigoroso',
  };

  static String _rigorDescription(CorrectionRigor r) => switch (r) {
    CorrectionRigor.relaxed =>
      'Só corrige o que atrapalha o entendimento. Bom para ganhar fluência',
    CorrectionRigor.balanced =>
      'Corrige o que importa para o seu nível e deixa passar deslizes pequenos',
    CorrectionRigor.strict =>
      'Corrige todo erro claro, um de cada vez. Bom para afinar a gramática',
  };
  static String speechRateLabel(SpeechRate r) => switch (r) {
    SpeechRate.normal => 'Normal',
    SpeechRate.slow => 'Lenta',
    SpeechRate.verySlow => 'Muito lenta',
  };

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppSettings>(
      valueListenable: appSettings,
      builder: (context, s, _) => AppScreen(
        caption: 'Deixe o app do seu jeito',
        title: 'Configurações',
        showBack: true,
        // ignore: sort_child_properties_last
        children: [
          const SectionLabel('Idioma e nível'),
          ConfigCard(
            icon: Icons.translate_rounded,
            title: s.targetLanguage,
            subtitle: 'Idioma de estudo',
            onTap: () => showOptionsSheet(
              context: context,
              title: 'Idioma de estudo',
              options: supportedLanguages,
              selected: s.targetLanguage,
              label: (l) => l,
              onSelect: (l) =>
                  appSettings.update((c) => c.copyWith(targetLanguage: l)),
            ),
          ),
          ConfigCard(
            icon: Icons.school_rounded,
            title: s.cefrLevel.label,
            subtitle: 'Nível',
            onTap: () => showOptionsSheet<CefrLevel>(
              context: context,
              title: 'Nível',
              options: CefrLevel.values,
              selected: s.cefrLevel,
              label: (l) => l.label,
              description: (l) => l.description,
              onSelect: (l) =>
                  appSettings.update((c) => c.copyWith(cefrLevel: l)),
            ),
          ),
          const SectionLabel('Sessão'),
          ConfigCard(
            icon: Icons.repeat_rounded,
            title: paceLabel(s.mode, s.intervalSeconds),
            subtitle: 'Modo da sessão',
            onTap: () => showOptionsSheet<_Pace>(
              context: context,
              title: 'Modo da sessão',
              options: _paces,
              selected: s.mode == SessionMode.continuous
                  ? (mode: SessionMode.continuous, seconds: 0)
                  : (mode: SessionMode.spaced, seconds: s.intervalSeconds),
              label: (p) => paceLabel(p.mode, p.seconds),
              description: _paceDescription,
              onSelect: (p) => appSettings.update(
                (c) => c.copyWith(
                  mode: p.mode,
                  intervalSeconds: p.mode == SessionMode.spaced
                      ? p.seconds
                      : null,
                ),
              ),
            ),
          ),
          ConfigCard(
            icon: Icons.speed_rounded,
            title: speechRateLabel(s.speechRate),
            subtitle: 'Velocidade da fala',
            onTap: () => showOptionsSheet<SpeechRate>(
              context: context,
              title: 'Velocidade da fala',
              options: SpeechRate.values,
              selected: s.speechRate,
              label: speechRateLabel,
              onSelect: (r) =>
                  appSettings.update((c) => c.copyWith(speechRate: r)),
            ),
          ),
          ConfigCard(
            icon: Icons.rule_rounded,
            title: rigorLabel(s.rigor),
            subtitle: 'Rigor das correções',
            onTap: () => showOptionsSheet<CorrectionRigor>(
              context: context,
              title: 'Rigor das correções',
              options: CorrectionRigor.values,
              selected: s.rigor,
              label: rigorLabel,
              description: _rigorDescription,
              onSelect: (r) => appSettings.update((c) => c.copyWith(rigor: r)),
            ),
          ),
          const SectionLabel('Escuta'),
          _SwitchCard(
            title: 'Esconder o texto da IA',
            subtitle: 'Treine a compreensão só ouvindo. Toque no balão para ver o texto.',
            value: s.hideAiText,
            onChanged: (v) =>
                appSettings.update((c) => c.copyWith(hideAiText: v)),
          ),
        ],
        // Secundário (coluna da direita em telas largas).
        sideChildren: [
          if (!kIsWeb) ...[
            const SectionLabel('Reconhecimento de fala'),
          const SttModelSection(),
          const SectionLabel('Vozes naturais'),
            const VoicesSection(),
          ],
          const SectionLabel('Memória'),
          _MemorySection(
            key: ValueKey(s.targetLanguage),
            language: s.targetLanguage,
          ),
          const SectionLabel('Desenvolvimento'),
          _SwitchCard(
            title: 'Mostrar informações de debug',
            subtitle: 'Confiança da fala, tempos, IA em uso e estados',
            value: s.showDebugInfo,
            onChanged: (v) =>
                appSettings.update((c) => c.copyWith(showDebugInfo: v)),
          ),
          _LinkCard(
            title: 'Teste do reconhecimento local',
            subtitle:
                'Experimental: compara o reconhecimento no tablet com o da nuvem',
            onTap: () => Navigator.pushNamed(context, AppRouter.sttLab),
          ),
          if (kDebugMode)
            ListenableBuilder(
              listenable: driveModeProvider,
              builder: (context, _) => _SwitchCard(
                title: 'Simular modo carro',
                subtitle: 'Abre a tela de conversa do carro',
                value: driveModeProvider.isDriving,
                onChanged: driveModeProvider.setDrivingOverride,
              ),
            ),
          const SizedBox(height: Space.xl),
          const Center(child: BrandMark(size: 22)),
          const SizedBox(height: Space.xs),
          const Center(child: Text('Versão de teste', style: AppText.caption)),
        ],
      ),
    );
  }
}

/// Cartão que leva a outra tela, no mesmo estilo dos cartões de escolha.
class _LinkCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _LinkCard({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s),
      child: Material(
        color: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.m),
          side: const BorderSide(color: AppColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: Space.l,
            vertical: Space.xs,
          ),
          title: Text(title, style: AppText.subtitle.copyWith(fontSize: 15)),
          subtitle: Text(subtitle, style: AppText.caption),
          trailing:
              const Icon(Icons.chevron_right_rounded, color: AppColors.textFaint),
          onTap: onTap,
        ),
      ),
    );
  }
}

/// Opção de liga e desliga, no mesmo estilo dos cartões de escolha.
class _SwitchCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  const _SwitchCard({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s),
      child: Material(
        color: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.m),
          side: const BorderSide(color: AppColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: Space.l,
            vertical: Space.xs,
          ),
          title: Text(title, style: AppText.subtitle.copyWith(fontSize: 15)),
          subtitle: Text(subtitle, style: AppText.caption),
          value: value,
          onChanged: onChanged,
        ),
      ),
    );
  }
}
