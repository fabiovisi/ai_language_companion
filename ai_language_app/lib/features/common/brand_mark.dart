import 'package:flutter/material.dart';

import '../../app/brand.dart';
import '../../domain/session/session_state.dart';
import '../conversation/chat_widgets.dart';

/// Símbolo e nome do app: o "organismo" da IA, pequeno, ao lado do nome.
class BrandMark extends StatelessWidget {
  final double size; // diâmetro do organismo
  const BrandMark({super.key, this.size = 20});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AiOrb(
          size: size,
          color: AppColors.primary,
          energy: orbMotion(SessionState.listening).energy,
        ),
        Text(Brand.name,
            style: AppText.title.copyWith(fontSize: size * 1.05)),
      ],
    );
  }
}
