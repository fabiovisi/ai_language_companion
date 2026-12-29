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
    expect(find.text('Resumo da aula'), findsOneWidget);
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

  testWidgets('modo só áudio: a fala da IA fica escondida até tocar', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const messages = [
      ChatMessage(ChatKind.ai, 'Where did you learn to surf?'),
      ChatMessage(ChatKind.user, 'In Florianópolis.'),
      ChatMessage(ChatKind.help, 'A palavra {surf} significa "surfar".'),
    ];
    await tester.pumpWidget(MaterialApp(
      home: ChatLayout(
        title: 'Inglês',
        messages: messages,
        color: ChatColors.listening,
        hideAiText: true,
        leftButton: const SizedBox(),
        rightButton: const SizedBox(),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    // A fala da IA no idioma da aula fica escondida...
    expect(find.text('Where did you learn to surf?'), findsNothing);
    expect(find.text('Toque para ver o texto'), findsOneWidget);
    // ...mas a sua fala e a ajuda em português continuam à vista.
    expect(find.text('In Florianópolis.'), findsOneWidget);
    expect(find.textContaining('significa'), findsOneWidget);

    await tester.tap(find.text('Toque para ver o texto'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Where did you learn to surf?'), findsOneWidget);
    expect(find.text('Toque para ver o texto'), findsNothing);
  });

  testWidgets('balão de clareza mostra a nota e o que treinar', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: const [
          ChatBubble(
              message: ChatMessage(ChatKind.result, 'Muito bom!',
                  score: 85, hint: 'Para treinar: learned')),
          ChatBubble(
              message: ChatMessage(ChatKind.result, 'Vamos tentar de novo.',
                  score: 30)),
        ]),
      ),
    ));
    expect(find.text('85%'), findsOneWidget);
    expect(find.text('30%'), findsOneWidget);
    expect(find.text('Para treinar: learned'), findsOneWidget);
    expect(find.text('Clareza'), findsNWidgets(2));
    // Cores: verde-água para nota alta, laranja para nota baixa.
    expect(scoreColor(95), ChatColors.listening);
    expect(scoreColor(70), ChatColors.processing);
    expect(scoreColor(30), ChatColors.correction);
    expect(tester.takeException(), isNull);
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
