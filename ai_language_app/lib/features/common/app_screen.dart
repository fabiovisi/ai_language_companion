import 'package:flutter/material.dart';

import '../../app/brand.dart';
import 'brand_mark.dart';

/// Estrutura comum das telas do app (tela inicial, Configurações...): o mesmo
/// fundo, o mesmo topo com a marca, o mesmo título grande e a mesma largura
/// máxima no tablet. Assim todas as telas parecem do mesmo app.
class AppScreen extends StatelessWidget {
  /// Linha pequena acima do título (ex.: a saudação).
  final String caption;
  final String title;

  /// Mostra a seta de voltar, à esquerda da marca.
  final bool showBack;

  /// Botões do canto direito do topo.
  final List<Widget> actions;

  /// Conteúdo rolável, abaixo do título.
  final List<Widget> children;

  /// Fixo no rodapé, fora da rolagem (ex.: o botão principal).
  final Widget? bottom;

  const AppScreen({
    super.key,
    required this.caption,
    required this.title,
    required this.children,
    this.showBack = false,
    this.actions = const [],
    this.bottom,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: AppColors.screenGradient),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              // Tablet: o conteúdo não se espalha pela tela inteira.
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                children: [
                  // Topo: (voltar) marca ... ações.
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                        showBack ? Space.xs : Space.xl, Space.m, Space.s, 0),
                    child: Row(
                      children: [
                        if (showBack)
                          IconButton(
                            icon: const Icon(Icons.arrow_back_rounded,
                                color: AppColors.text),
                            tooltip: 'Voltar',
                            onPressed: () => Navigator.maybePop(context),
                          ),
                        const BrandMark(size: 28),
                        const Spacer(),
                        ...actions,
                      ],
                    ),
                  ),
                  Expanded(
                    // A lista some aos poucos atrás do rodapé, sem corte seco.
                    child: ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (rect) => LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: const [
                          Colors.black,
                          Colors.black,
                          Colors.transparent,
                        ],
                        stops: [0.0, bottom == null ? 1.0 : 0.94, 1.0],
                      ).createShader(rect),
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(
                            Space.xl, Space.l, Space.xl, Space.xl),
                        children: [
                          Text(caption,
                              style: AppText.caption.copyWith(fontSize: 15)),
                          const SizedBox(height: Space.xs),
                          Text(title, style: AppText.display),
                          const SizedBox(height: Space.xl),
                          ...children,
                        ],
                      ),
                    ),
                  ),
                  if (bottom != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                          Space.xl, Space.s, Space.xl, Space.xl),
                      child: bottom,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
