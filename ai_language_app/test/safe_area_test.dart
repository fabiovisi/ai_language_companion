import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/features/conversation/chat_widgets.dart';

void main() {
  testWidgets('o contorno de luz não invade a barra de notificações',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1280);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 40, bottom: 24);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: ChatLayout(
        title: 'Inglês',
        messages: const [ChatMessage(ChatKind.ai, 'Hi!')],
        color: ChatColors.listening,
        leftButton: const SizedBox(),
        rightButton: const SizedBox(),
      ),
    ));
    final glow = tester.getRect(find.byType(ScreenGlow));
    expect(glow.top, 40);
    expect(glow.bottom, 1280 - 24);
  });
}
