import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/core/services/neural_voices.dart';
import 'package:ai_language_app/features/conversation/chat_widgets.dart';

void main() {
  testWidgets('balão de correção destaca as palavras que mudam',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: ChatBubble(
          message: ChatMessage(
            ChatKind.correction,
            'Use o passado para ações que já aconteceram.',
            said: 'Yesterday I walk to the park',
            correct: 'Yesterday I walked to the park.',
            hint: 'Diga a frase de novo.',
          ),
        ),
      ),
    ));
    expect(find.text('Use o passado para ações que já aconteceram.'),
        findsOneWidget);
    expect(find.text('Você disse'), findsOneWidget);
    expect(find.text('O certo é'), findsOneWidget);

    // As palavras que mudam vêm em negrito, cada uma com a sua cor.
    TextSpan? spanOf(String word) {
      for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
        TextSpan? found;
        rich.text.visitChildren((s) {
          if (s is TextSpan && s.text == word) {
            found = s;
            return false;
          }
          return true;
        });
        if (found != null) return found;
      }
      return null;
    }

    final wrong = spanOf('walk');
    final right = spanOf('walked');
    expect(wrong?.style?.fontWeight, FontWeight.w800);
    expect(right?.style?.fontWeight, FontWeight.w800);
    expect(wrong?.style?.color, ChatColors.error);
    expect(right?.style?.color, ChatColors.listening);
  });

  test('voz em português mais lenta e silêncio no fim do áudio', () {
    expect(neuralVoiceFor('pt_BR')!.speedFactor, lessThan(1.0));
    expect(neuralVoiceFor('en_US')!.speedFactor, 1.0);
    final padded = withTrailingSilence(Float32List.fromList([0.5, 0.5]), 1000);
    expect(padded.length, 2 + 250);
    expect(padded.sublist(2).every((v) => v == 0), isTrue);
  });
}
