import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/domain/session/lesson_summary.dart';
import 'package:ai_language_app/domain/session/session_state.dart';
import 'package:ai_language_app/features/conversation/chat_widgets.dart';

void main() {
  testWidgets('balões de todos os tipos, círculo e botões', (tester) async {
    final tracker = LessonTracker()..start(DateTime(2026, 1, 1, 10));
    tracker.addAnswer();
    tracker.addCorrection('I went to the park.');
    final summary = tracker.summary(DateTime(2026, 1, 1, 10, 12));
    final messages = [
      const ChatMessage(ChatKind.ai, 'Hi! Do you like surfing?'),
      const ChatMessage(ChatKind.user, 'Yes, I love it.'),
      const ChatMessage(ChatKind.command, 'Pausar a aula'),
      const ChatMessage(ChatKind.system, 'Aula pausada.'),
      const ChatMessage(ChatKind.help, 'A palavra {surf} significa "surfar".',
          sentence: 'Do you like surfing?'),
      const ChatMessage(ChatKind.correction, 'O passado de {go} é {went}.',
          hint: 'Diga a frase de novo.'),
      ChatMessage(ChatKind.summary, '', summary: summary),
    ];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            Expanded(
              child: ListView(
                children: [for (final m in messages) ChatBubble(message: m)],
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                CornerButton(icon: Icons.pause, label: 'Pausar', onTap: () {}),
                AiOrb(color: stateColor(SessionState.interval), progress: 0.5),
                const CornerButton(
                    icon: Icons.close, label: 'Encerrar', onTap: null),
              ],
            ),
          ],
        ),
      ),
    ));

    expect(tester.takeException(), isNull);
    expect(find.text('Yes, I love it.'), findsOneWidget);
    expect(find.text('RESUMO DA AULA'), findsOneWidget);
    expect(find.text('Pausar'), findsOneWidget);
  });

  testWidgets('a conversa sempre volta ao fim, com os três pontos visíveis',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final messages = [
      for (var i = 0; i < 30; i++)
        ChatMessage(i.isEven ? ChatKind.ai : ChatKind.user, 'Mensagem $i'),
    ];
    final scroll = ScrollController();
    Widget layout(ChatActivity activity) => MaterialApp(
          home: ChatLayout(
            title: 'Inglês',
            messages: messages,
            controller: scroll,
            color: ChatColors.listening,
            activity: activity,
            leftButton: const SizedBox(),
            rightButton: const SizedBox(),
          ),
        );

    await tester.pumpWidget(layout(ChatActivity.none));
    expect(find.text('Mensagem 29'), findsOneWidget); // abre no fim

    // O aluno rolou para cima; depois o app passa a ouvir: volta ao fim.
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump();
    expect(find.text('Mensagem 29'), findsNothing);
    await tester.pumpWidget(layout(ChatActivity.userSpeaking));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(scroll.offset, 0);
    final dots = tester.getRect(find.byType(TypingBubble));
    final list = tester.getRect(find.byType(ListView));
    expect(dots.bottom, lessThanOrEqualTo(list.bottom));
    expect(dots.top, greaterThanOrEqualTo(list.top));

    // Balão novo: continua no fim.
    messages.add(const ChatMessage(ChatKind.user, 'Mensagem nova'));
    await tester.pumpWidget(layout(ChatActivity.none));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Mensagem nova'), findsOneWidget);
  });

  test('cor por estado', () {
    expect(stateColor(SessionState.listening), ChatColors.listening);
    expect(stateColor(SessionState.aiSpeaking), ChatColors.speaking);
    expect(stateColor(SessionState.aiSpeaking, correcting: true),
        ChatColors.correction);
    expect(stateColor(SessionState.processing), ChatColors.processing);
    expect(stateColor(SessionState.noConnectivity), ChatColors.error);
  });
}
