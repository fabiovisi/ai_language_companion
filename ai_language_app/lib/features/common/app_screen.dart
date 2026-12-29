import 'package:flutter/material.dart';

import '../../app/brand.dart';
import 'brand_mark.dart';

/// Medidas do layout responsivo. Abaixo de [wideBreakpoint] (celular ou tablet
/// em pé) as telas usam uma coluna; a partir dele (tablet deitado, monitor),
/// duas.
abstract final class Layout {
  static const wideBreakpoint = 900.0;
  static const narrowMaxWidth = 640.0;
  static const wideMaxWidth = 1120.0;
  static const wideSideWidth = 400.0;

  static bool isWide(double width) => width >= wideBreakpoint;
}

/// Estrutura comum das telas do app (tela inicial, Configurações...): o mesmo
/// fundo, o mesmo topo com a marca, o mesmo título grande e a mesma largura
/// máxima. Assim todas as telas parecem do mesmo app.
///
/// Em telas largas, com [sideChildren], o conteúdo se divide em duas colunas:
/// à esquerda o título, [children] e [bottom]; à direita, [sideChildren].
/// Em telas estreitas, tudo vai numa coluna só: título, [children],
/// [sideChildren] e, fixo no rodapé, [bottom].
class AppScreen extends StatelessWidget {
  /// Linha pequena acima do título (ex.: a saudação).
  final String caption;
  final String title;

  /// Mostra a seta de voltar, à esquerda da marca.
  final bool showBack;

  /// Botões do canto direito do topo.
  final List<Widget> actions;

  /// Conteúdo principal, abaixo do título.
  final List<Widget> children;

  /// Conteúdo secundário: segue o principal numa coluna só, ou ocupa a coluna
  /// da direita em telas largas.
  final List<Widget> sideChildren;

  /// Fixo no rodapé, fora da rolagem (ex.: o botão principal).
  final Widget? bottom;

  const AppScreen({
    super.key,
    required this.caption,
    required this.title,
    required this.children,
    this.sideChildren = const [],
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
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide =
                  Layout.isWide(constraints.maxWidth) && sideChildren.isNotEmpty;
              return Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: wide ? Layout.wideMaxWidth : Layout.narrowMaxWidth,
                  ),
                  child: Column(
                    children: [
                      _header(context),
                      Expanded(child: wide ? _wideBody() : _narrowBody()),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  // Topo: (voltar) marca ... ações.
  Widget _header(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      showBack ? Space.xs : Space.xl,
      Space.m,
      Space.s,
      0,
    ),
    child: Row(
      children: [
        if (showBack)
          IconButton(
            icon: const Icon(Icons.arrow_back_rounded, color: AppColors.text),
            tooltip: 'Voltar',
            onPressed: () => Navigator.maybePop(context),
          ),
        const BrandMark(size: 28),
        const Spacer(),
        ...actions,
      ],
    ),
  );

  List<Widget> get _titleBlock => [
    Text(caption, style: AppText.caption.copyWith(fontSize: 15)),
    const SizedBox(height: Space.xs),
    Text(title, style: AppText.display),
    const SizedBox(height: Space.xl),
  ];

  Widget _bottomBar() => Padding(
    padding: const EdgeInsets.fromLTRB(Space.xl, Space.s, Space.xl, Space.xl),
    child: bottom,
  );

  // Uma coluna: título, conteúdo principal e secundário; botão fixo embaixo.
  Widget _narrowBody() => Column(
    children: [
      Expanded(
        child: _FadeList(
          fadeBottom: bottom != null,
          children: [..._titleBlock, ...children, ...sideChildren],
        ),
      ),
      if (bottom != null) _bottomBar(),
    ],
  );

  // Duas colunas: título e principal à esquerda; secundário à direita.
  Widget _wideBody() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: Layout.wideSideWidth,
        child: Column(
          children: [
            Expanded(
              child: _FadeList(
                fadeBottom: bottom != null,
                children: [..._titleBlock, ...children],
              ),
            ),
            if (bottom != null) _bottomBar(),
          ],
        ),
      ),
      Expanded(
        child: _FadeList(
          fadeBottom: false,
          // Alinha com o título da coluna da esquerda.
          topPadding: Space.l + 72,
          children: sideChildren,
        ),
      ),
    ],
  );
}

/// Lista rolável que some aos poucos na borda de baixo, quando há um rodapé
/// fixo, sem corte seco.
class _FadeList extends StatelessWidget {
  final List<Widget> children;
  final bool fadeBottom;
  final double topPadding;
  const _FadeList({
    required this.children,
    required this.fadeBottom,
    this.topPadding = Space.l,
  });

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (rect) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const [Colors.black, Colors.black, Colors.transparent],
        stops: [0.0, fadeBottom ? 0.94 : 1.0, 1.0],
      ).createShader(rect),
      child: ListView(
        padding: EdgeInsets.fromLTRB(Space.xl, topPadding, Space.xl, Space.xl),
        children: children,
      ),
    );
  }
}
