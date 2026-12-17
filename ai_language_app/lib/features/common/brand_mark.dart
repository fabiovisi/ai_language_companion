import 'package:flutter/material.dart';

import '../../app/brand.dart';

/// Símbolo do app: dois balões de conversa que se cruzam (violeta e
/// verde-água, as cores da marca). Imagem fixa, desenhada em código.
class BrandLogo extends StatelessWidget {
  final double size;

  /// Cor do fundo, para o contorno que separa os dois balões.
  final Color gap;
  const BrandLogo({super.key, this.size = 32, this.gap = AppColors.background});

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.square(size),
        painter: BrandLogoPainter(gap: gap),
      );
}

class BrandLogoPainter extends CustomPainter {
  final Color gap;
  const BrandLogoPainter({this.gap = AppColors.background});

  // Balão arredondado com a ponta virada para baixo, à esquerda ou à direita.
  static Path bubble(Rect r, {required bool tailLeft}) {
    final radius = r.shortestSide * 0.34;
    final body = Path()
      ..addRRect(RRect.fromRectAndRadius(r, Radius.circular(radius)));
    final tailW = r.width * 0.26;
    final tailH = r.height * 0.30;
    final x = tailLeft ? r.left + radius * 0.45 : r.right - radius * 0.45;
    final dir = tailLeft ? 1.0 : -1.0;
    final tail = Path()
      ..moveTo(x, r.bottom - radius)
      ..lineTo(x, r.bottom + tailH)
      ..lineTo(x + dir * tailW, r.bottom - radius * 0.2)
      ..close();
    return Path.combine(PathOperation.union, body, tail);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    // Balão grande (violeta), atrás.
    final big = bubble(Rect.fromLTWH(w * 0.02, h * 0.02, w * 0.64, h * 0.52),
        tailLeft: true);
    canvas.drawPath(
      big,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF6B63F0), Color(0xFF8B5CF6)],
        ).createShader(Offset.zero & size),
    );
    // Balão menor (verde-água), na frente, com um contorno que o separa.
    final small = bubble(Rect.fromLTWH(w * 0.34, h * 0.34, w * 0.64, h * 0.50),
        tailLeft: false);
    canvas.drawPath(
      small,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.07
        ..strokeJoin = StrokeJoin.round
        ..color = gap,
    );
    canvas.drawPath(
      small,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2DD4BF), Color(0xFF38BDF8)],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(covariant BrandLogoPainter old) => old.gap != gap;
}

/// Símbolo e nome do app, lado a lado.
class BrandMark extends StatelessWidget {
  final double size; // tamanho do símbolo
  const BrandMark({super.key, this.size = 30});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        BrandLogo(size: size),
        SizedBox(width: size * 0.3),
        Text(Brand.name,
            style: AppText.title.copyWith(
                fontSize: size * 0.8, fontWeight: FontWeight.w800)),
      ],
    );
  }
}
