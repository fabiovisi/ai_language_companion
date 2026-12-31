import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/core/services/hesitation.dart';
import 'package:ai_language_app/features/conversation/chat_widgets.dart';

Widget _chat(List<ChatMessage> messages) => MaterialApp(
      home: ChatLayout(
        title: 'Inglês',
        messages: messages,
        color: ChatColors.listening,
        leftButton: const SizedBox(),
        rightButton: const SizedBox(),
      ),
    );

void main() {
  testWidgets('cada frase avaliada tem o seu ícone; sem avaliação, nenhum',
      (tester) async {
    await tester.pumpWidget(_chat(const [
      ChatMessage(ChatKind.user, 'I went to the park.',
          mark: SpeechMark.correct),
      ChatMessage(ChatKind.user, 'I go to the park.', mark: SpeechMark.error),
      ChatMessage(ChatKind.user, 'I went to the park.',
          mark: SpeechMark.attention, markNote: hesitationTip),
      ChatMessage(ChatKind.user, 'What does park mean?'),
    ]));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    expect(find.byIcon(Icons.cancel_rounded), findsOneWidget);
    expect(find.byIcon(Icons.error_rounded), findsOneWidget);
    expect(find.byType(SpeechMarkIcon), findsNWidgets(3));
  });

  testWidgets('tocar na frase de atenção mostra e esconde a dica',
      (tester) async {
    await tester.pumpWidget(_chat(const [
      ChatMessage(ChatKind.user, 'I went to the park.',
          mark: SpeechMark.attention, markNote: hesitationTip),
    ]));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(hesitationTip), findsNothing);
    await tester.tap(find.text('I went to the park.'));
    await tester.pump();
    expect(find.text(hesitationTip), findsOneWidget);
    await tester.tap(find.text('I went to the park.'));
    await tester.pump();
    expect(find.text(hesitationTip), findsNothing);
  });

  testWidgets('conversa apagada: dica aberta não passa para o balão novo',
      (tester) async {
    final messages = <ChatMessage>[
      const ChatMessage(ChatKind.user, 'cold walter',
          mark: SpeechMark.attention, markNote: 'dica antiga'),
    ];
    await tester.pumpWidget(_chat(messages));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('cold walter'));
    await tester.pump();
    expect(find.text('dica antiga'), findsOneWidget);

    // Fase nova: a conversa é apagada e outra frase de atenção ocupa a MESMA
    // posição (a primeira), onde a dica antiga estava aberta.
    await tester.pumpWidget(_chat(const []));
    await tester.pumpWidget(_chat(const [
      ChatMessage(ChatKind.user, 'next wick',
          mark: SpeechMark.attention, markNote: 'dica nova'),
    ]));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('dica antiga'), findsNothing);
    expect(find.text('dica nova'), findsNothing); // fechada até tocar
  });

  testWidgets('frase com erro não abre nada ao tocar (a correção vem em seguida)',
      (tester) async {
    await tester.pumpWidget(_chat(const [
      ChatMessage(ChatKind.user, 'I go to the park.',
          mark: SpeechMark.error, markNote: 'não deve aparecer'),
    ]));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('I go to the park.'));
    await tester.pump();
    expect(find.text('não deve aparecer'), findsNothing);
  });

  test('item escondido: uma bolinha por letra, espaços e pontuação ficam', () {
    expect(maskText('cold water'), '•••• •••••');
    expect(maskText("Can't stop!"), "•••'• ••••!");
  });

  testWidgets('balão da IA com tradução e balão escondido', (tester) async {
    await tester.pumpWidget(_chat(const [
      ChatMessage(ChatKind.ai, 'cold water', translation: 'água gelada'),
      ChatMessage(ChatKind.ai, '•••• •••••', masked: true),
    ]));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('cold water'), findsOneWidget);
    expect(find.text('água gelada'), findsOneWidget);
    expect(find.byIcon(Icons.translate_rounded), findsOneWidget);
    expect(find.text('•••• •••••'), findsOneWidget);
  });

  test('a avaliação mantém o texto da frase', () {
    const m = ChatMessage(ChatKind.user, 'I went home.');
    final marked = m.withMark(SpeechMark.attention, note: 'nota');
    expect(marked.text, 'I went home.');
    expect(marked.kind, ChatKind.user);
    expect(marked.mark, SpeechMark.attention);
    expect(marked.markNote, 'nota');
  });
}
