import 'package:flutter/material.dart';

import '../../app/brand.dart';

// Componentes de escolha usados pela Home e pelas Configurações.

const _accent = AppColors.primary;

/// Título pequeno de uma seção.
class SectionLabel extends StatelessWidget {
  final String text;
  const SectionLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(
          bottom: Space.s, top: Space.l, left: Space.xs),
      child: Text(text, style: AppText.label),
    );
  }
}

/// Cartão de uma escolha: ícone num quadrado colorido, título e detalhe.
class ConfigCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const ConfigCard({
    super.key,
    required this.icon,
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
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(Space.l),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: _accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(Radii.s + 2),
                  ),
                  child: Icon(icon, color: _accent, size: 24),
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
                const Icon(Icons.chevron_right_rounded,
                    color: AppColors.textFaint),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Lista de opções em uma folha que sobe da parte de baixo da tela.
/// [description], se informado, mostra um texto de apoio em cada opção.
void showOptionsSheet<T>({
  required BuildContext context,
  required String title,
  required List<T> options,
  required T selected,
  required String Function(T) label,
  String Function(T)? description,
  required void Function(T) onSelect,
}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  Space.xl, 0, Space.xl, Space.m),
              child: Text(title, style: AppText.title),
            ),
            ...options.map((option) {
              final isSelected = option == selected;
              return ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: Space.xl),
                title: Text(label(option),
                    style: AppText.subtitle.copyWith(
                        color: isSelected ? _accent : AppColors.text)),
                subtitle: description != null
                    ? Text(description(option), style: AppText.caption)
                    : null,
                trailing: isSelected
                    ? const Icon(Icons.check_rounded, color: _accent)
                    : null,
                onTap: () {
                  onSelect(option);
                  Navigator.pop(sheetContext);
                },
              );
            }),
            const SizedBox(height: Space.l),
          ],
        ),
      ),
    ),
  );
}
