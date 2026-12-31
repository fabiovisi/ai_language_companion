import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app/brand.dart';
import '../../app/router.dart';
import '../../core/drive_mode/drive_mode_provider.dart';
import '../../core/storage/drill_progress_store.dart';
import '../../core/storage/progress_store.dart';
import '../../domain/drill/drill_progress.dart';
import '../../core/storage/settings_controller.dart';
import '../../domain/models/app_settings.dart';
import '../../domain/models/cefr_level_labels.dart';
import '../common/app_screen.dart';
import '../common/option_widgets.dart';
import '../common/primary_button.dart';
import 'progress_card.dart';
import 'voices_alert.dart';
import '../settings/settings_screen.dart';

/// Saudação conforme a hora do dia.
String greetingFor(DateTime now) {
  final h = now.hour;
  if (h >= 5 && h < 12) return 'Bom dia';
  if (h >= 12 && h < 18) return 'Boa tarde';
  return 'Boa noite';
}

/// Um tema de conversa: nome (o mesmo que a IA recebe), ícone e cor.
typedef HomeTopic = ({String name, IconData icon, Color color});

/// O tema livre não é enviado à IA: ela deixa o aluno escolher o assunto.
const freeTopicName = 'Tema livre';

const homeTopics = <HomeTopic>[
  (
    name: freeTopicName,
    icon: Icons.auto_awesome_rounded,
    color: Color(0xFF8B7CFF),
  ),
  (
    name: 'Apresentações pessoais',
    icon: Icons.waving_hand_rounded,
    color: Color(0xFFFFB547),
  ),
  (
    name: 'Encontros sociais',
    icon: Icons.groups_rounded,
    color: Color(0xFFFF7AA8),
  ),
  (
    name: 'Viagem',
    icon: Icons.flight_takeoff_rounded,
    color: Color(0xFF5FA8FF),
  ),
  (
    name: 'Compras e serviços',
    icon: Icons.shopping_bag_rounded,
    color: Color(0xFF2DD4BF),
  ),
  (
    name: 'Trabalho e networking',
    icon: Icons.work_rounded,
    color: Color(0xFFC08BFF),
  ),
  (
    name: 'Saúde e emergências',
    icon: Icons.favorite_rounded,
    color: Color(0xFFFF5C6C),
  ),
  (
    name: 'Cultura e entretenimento',
    icon: Icons.movie_rounded,
    color: Color(0xFFFF8A4C),
  ),
];

/// Tela inicial: começar a conversar rápido. As escolhas que quase não
/// mudam ficam nas Configurações; o tema, que muda mais, fica aqui.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  // Números da semana, para o cartão de progresso (null até carregar).
  ProgressStats? _stats;
  // Fase do exercício de repetir frases no idioma escolhido.
  DrillProgress? _drill;
  // Muda ao voltar das Configurações, para refazer a checagem das vozes.
  int _voicesCheck = 0;

  @override
  void initState() {
    super.initState();
    driveModeProvider.check();
    _loadStats();
  }

  Future<void> _loadStats() async {
    final all = await progressStore.loadAll();
    final s = appSettings.value;
    final drill = await drillProgressStore.load(s.targetLanguage, s.cefrLevel);
    if (!mounted) return;
    setState(() {
      _stats = ProgressStore.statsFor(all, DateTime.now());
      _drill = drill;
    });
  }

  // Exercício de repetição de frases (mesma tela de aula, outro caminho).
  Future<void> _startDrill() async {
    final s = appSettings.value;
    await Navigator.pushNamed(
      context,
      AppRouter.drill,
      arguments: (s.toStudentProfile(), s.toSessionConfig()),
    );
    if (mounted) _loadStats();
  }

  Future<void> _startSession() async {
    if (!kDebugMode || !driveModeProvider.isDriving) {
      await driveModeProvider.check();
    }
    if (!mounted) return;
    final s = appSettings.value;
    final route = driveModeProvider.isDriving
        ? AppRouter.drivingConversation
        : AppRouter.conversation;
    await Navigator.pushNamed(
      context,
      route,
      arguments: (s.toStudentProfile(), s.toSessionConfig()),
    );
    // Voltou da aula: atualiza os números.
    if (mounted) _loadStats();
  }

  Future<void> _openSettings() async {
    await Navigator.pushNamed(context, AppRouter.settings);
    if (!mounted) return;
    setState(() => _voicesCheck++);
    _loadStats(); // o idioma pode ter mudado (e com ele a fase)
  }

  void _selectTopic(String name) => appSettings.update(
    (c) => c.copyWith(topic: () => name == freeTopicName ? null : name),
  );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppSettings>(
      valueListenable: appSettings,
      builder: (context, s, _) {
        final selected = s.topic ?? freeTopicName;
        final stats = _stats;
        return AppScreen(
          caption: greetingFor(DateTime.now()),
          title: 'Vamos conversar?',
          actions: [
            IconButton(
              icon: const Icon(
                Icons.settings_rounded,
                color: AppColors.textMuted,
              ),
              tooltip: 'Configurações',
              onPressed: _openSettings,
            ),
          ],
          bottom: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PrimaryButton(
                label: 'Começar a conversar',
                icon: Icons.mic_rounded,
                onPressed: _startSession,
              ),
              const SizedBox(height: Space.s),
              SecondaryButton(
                label: _drill == null
                    ? 'Repetir frases'
                    : 'Repetir frases · fase ${_drill!.stage.number}',
                icon: Icons.record_voice_over_rounded,
                onPressed: _startDrill,
              ),
            ],
          ),
          // Principal: a prática de agora e o progresso.
          // ignore: sort_child_properties_last
          children: [
            VoicesAlert(
              key: ValueKey(_voicesCheck),
              onOpenSettings: _openSettings,
            ),
            _PracticeCard(
              title: '${s.targetLanguage} · ${s.cefrLevel.label}',
              subtitle:
                  'Fala ${SettingsScreen.speechRateLabel(s.speechRate).toLowerCase()}'
                  ' · ${SettingsScreen.paceLabel(s.mode, s.intervalSeconds).toLowerCase()}',
              onTap: _openSettings,
            ),
            if (stats != null && stats.hasHistory) ...[
              const SizedBox(height: Space.m),
              ProgressCard(stats: stats),
            ],
          ],
          // Secundário (coluna da direita em telas largas): os temas.
          sideChildren: [
            const SizedBox(height: Space.s),
            const SectionLabel('Sobre o que conversar?'),
            LayoutBuilder(
              builder: (context, c) {
                const gap = Space.m;
                // 2 colunas no celular; mais, se houver largura.
                final columns = (c.maxWidth / 220).floor().clamp(2, 4);
                final w = (c.maxWidth - gap * (columns - 1)) / columns;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final t in homeTopics)
                      SizedBox(
                        width: w,
                        // Mesma altura em todos; mais baixa quando os nomes
                        // cabem em uma linha.
                        height: w > 240 ? 112 : 132,
                        child: _TopicCard(
                          topic: t,
                          selected: t.name == selected,
                          onTap: () => _selectTopic(t.name),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        );
      },
    );
  }
}

/// Idioma, nível e ritmo: um resumo que leva às Configurações.
class _PracticeCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _PracticeCard({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.l),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Space.l),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: AppColors.brandGradient,
                  borderRadius: BorderRadius.circular(Radii.m),
                ),
                child: const Icon(
                  Icons.translate_rounded,
                  color: Colors.white,
                  size: 26,
                ),
              ),
              const SizedBox(width: Space.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppText.subtitle),
                    const SizedBox(height: 2),
                    Text(subtitle, style: AppText.caption),
                  ],
                ),
              ),
              const Icon(Icons.tune_rounded, color: AppColors.textFaint),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cartão de um tema: ícone colorido e o nome. Marcado quando escolhido.
class _TopicCard extends StatelessWidget {
  final HomeTopic topic;
  final bool selected;
  final VoidCallback onTap;
  const _TopicCard({
    required this.topic,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = topic.color;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        color: selected
            ? Color.alphaBlend(color.withValues(alpha: 0.14), AppColors.surface)
            : AppColors.surface,
        borderRadius: BorderRadius.circular(Radii.m),
        border: Border.all(
          color: selected ? color.withValues(alpha: 0.9) : AppColors.border,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.m),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(Space.l),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(Radii.s + 2),
                      ),
                      child: Icon(topic.icon, color: color, size: 22),
                    ),
                    if (selected)
                      Icon(Icons.check_circle_rounded, color: color, size: 22),
                  ],
                ),
                const SizedBox(height: Space.m),
                Flexible(
                  child: Text(
                    topic.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.subtitle.copyWith(fontSize: 15),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
