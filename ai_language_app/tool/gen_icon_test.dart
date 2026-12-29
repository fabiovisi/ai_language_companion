// Gera as imagens-base do ícone do aplicativo (símbolo dos dois balões) em
// assets/icon/. Não faz parte dos testes normais. Rodar com:
//   flutter test tool/gen_icon_test.dart
// Depois: dart run flutter_launcher_icons
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/features/common/brand_mark.dart';

const _bg = Color(0xFF0E1420);
const _size = 1024.0;

Future<void> _save(WidgetTester tester, String name, Widget widget,
    {double size = _size, String dir = 'assets/icon'}) async {
  tester.view.physicalSize = Size(size, size);
  tester.view.devicePixelRatio = 1;
  final key = GlobalKey();
  await tester.pumpWidget(Directionality(
    textDirection: TextDirection.ltr,
    child: RepaintBoundary(key: key, child: widget),
  ));
  await tester.pump();
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('imagens do ícone', (tester) async {
    addTearDown(tester.view.reset);
    // Ícone completo (aparelhos antigos e ícone redondo): fundo escuro com
    // um leve degradê e o símbolo no centro.
    await _save(
      tester,
      'icon',
      Container(
        width: _size,
        height: _size,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF172033), _bg],
          ),
        ),
        child: const BrandLogo(size: 620, gap: Color(0xFF111A2B)),
      ),
    );
    // Primeiro plano do ícone adaptável: só o símbolo, sobre transparente,
    // dentro da área segura (o Android recorta as bordas, em formas variadas).
    await _save(
      tester,
      'icon_foreground',
      Container(
        width: _size,
        height: _size,
        alignment: Alignment.center,
        child: const BrandLogo(size: 520, gap: _bg),
      ),
    );
    // Ícone da aba do navegador: só o símbolo, grande o bastante para ficar
    // nítido em telas de alta resolução (o navegador reduz sozinho).
    await _save(
      tester,
      'favicon',
      const SizedBox(
        width: 64,
        height: 64,
        child: Padding(
          padding: EdgeInsets.all(2),
          child: BrandLogo(size: 60, gap: _bg),
        ),
      ),
      size: 64,
      dir: 'web',
    );
  });
}
