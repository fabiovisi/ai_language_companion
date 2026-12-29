import 'package:flutter/material.dart';

import '../../app/brand.dart';
import '../../core/storage/progress_store.dart';

/// "Sua semana": minutos de prática, aulas, palavras novas e a sequência de
/// dias. Só aparece depois da primeira aula.
class ProgressCard extends StatelessWidget {
  final ProgressStats stats;
  const ProgressCard({super.key, required this.stats});

  @override
  Widget build(BuildContext context) {
    final empty = stats.lessons == 0;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        Space.l,
        Space.l,
        Space.l,
        Space.m,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(Radii.l),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            empty ? 'Sua semana' : 'Sua semana · últimos 7 dias',
            style: AppText.label,
          ),
          const SizedBox(height: Space.m),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Stat(
                value: '${stats.minutes}',
                unit: 'min',
                label: 'de prática',
                color: AppColors.primary,
              ),
              _Stat(
                value: '${stats.lessons}',
                label: stats.lessons == 1 ? 'aula' : 'aulas',
                color: AppColors.secondary,
              ),
              _Stat(
                value: '${stats.newWords}',
                label: stats.newWords == 1 ? 'palavra nova' : 'palavras novas',
                color: AppColors.processing,
              ),
              _Stat(
                value: '${stats.streakDays}',
                label: stats.streakDays == 1 ? 'dia seguido' : 'dias seguidos',
                color: AppColors.correction,
                icon: stats.streakDays > 0
                    ? Icons.local_fire_department_rounded
                    : null,
              ),
            ],
          ),
          if (empty) ...[
            const SizedBox(height: Space.m),
            const Text(
              'Nenhuma aula nos últimos 7 dias. Que tal uma agora?',
              style: AppText.caption,
            ),
          ],
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String value;
  final String? unit;
  final String label;
  final Color color;
  final IconData? icon;
  const _Stat({
    required this.value,
    required this.label,
    required this.color,
    this.unit,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Encolhe o número se faltar largura (fonte grande, tela estreita).
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                if (icon != null) ...[
                  Icon(icon, color: color, size: 20),
                  const SizedBox(width: 2),
                ],
                Text(
                  value,
                  style: AppText.display.copyWith(fontSize: 26, color: color),
                ),
                if (unit != null) ...[
                  const SizedBox(width: 3),
                  Text(unit!, style: AppText.caption),
                ],
              ],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption.copyWith(fontSize: 12),
          ),
        ],
      ),
    );
  }
}
