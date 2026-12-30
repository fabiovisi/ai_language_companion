import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/core/services/conversation_prompt.dart';
import 'package:ai_language_app/domain/session/session_state.dart';
import 'package:ai_language_app/features/conversation/chat_widgets.dart';

Widget _chat({
  required bool translatable,
  required Future<String?> Function(String) onTranslate,
}) =>
    MaterialApp(
      home: ChatLayout(
        title: 'English',
        messages: const [
          ChatMessage(ChatKind.ai, 'Do you like {surfing}?'),
          ChatMessage(ChatKind.user, 'Yes.'),
        ],
        color: stateColor(SessionState.paused),
        translatable: translatable,
        onTranslate: onTranslate,
        leftButton: CornerButton(icon: Icons.pause, label: 'Pausar', onTap: () {}),
        rightButton:
            const CornerButton(icon: Icons.close, label: 'Encerrar', onTap: null),
      ),
    );

void main() {
  testWidgets('pausada: tocar na fala da IA mostra e esconde a tradução',
      (tester) async {
    final asked = <String>[];
    await tester.pumpWidget(_chat(
      translatable: true,
      onTranslate: (text) async {
        asked.add(text);
        return 'Você gosta de surfar?';
      },
    ));
    expect(find.text('Você gosta de surfar?'), findsNothing);

    await tester.tap(find.textContaining('Do you like'));
    await _settle(tester);
    expect(find.text('Você gosta de surfar?'), findsOneWidget);
    expect(asked, ['Do you like "surfing"?']); // sem chaves

    await tester.tap(find.textContaining('Do you like'));
    await _settle(tester);
    expect(find.text('Você gosta de surfar?'), findsNothing);

    await tester.tap(find.textContaining('Do you like'));
    await _settle(tester);
    expect(find.text('Você gosta de surfar?'), findsOneWidget);
    expect(asked.length, 1); // mostrar de novo não chama a IA outra vez
  });

  testWidgets('sem pausa, tocar na fala não traduz', (tester) async {
    var calls = 0;
    await tester.pumpWidget(_chat(
      translatable: false,
      onTranslate: (_) async {
        calls++;
        return 'x';
      },
    ));
    await tester.tap(find.textContaining('Do you like'));
    await _settle(tester);
    expect(calls, 0);
  });

  testWidgets('tradução que falha avisa e permite tentar de novo',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(_chat(
      translatable: true,
      onTranslate: (_) async => ++calls == 1 ? null : 'Deu certo',
    ));
    await tester.tap(find.textContaining('Do you like'));
    await _settle(tester);
    expect(find.textContaining('Não foi possível traduzir'), findsOneWidget);
    await tester.tap(find.textContaining('Do you like'));
    await _settle(tester);
    expect(find.text('Deu certo'), findsOneWidget);
  });

  test('lê a tradução do JSON e ignora resposta vazia', () {
    expect(translationFromJson({'translation': ' Oi! '}), 'Oi!');
    expect(translationFromJson({'translation': ''}), isNull);
    expect(translationFromJson({}), isNull);
  });
}


Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}
