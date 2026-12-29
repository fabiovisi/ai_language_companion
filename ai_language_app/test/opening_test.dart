import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/core/services/conversation_prompt.dart';
import 'package:ai_language_app/domain/models/session_config.dart';
import 'package:ai_language_app/domain/models/student_profile.dart';

void main() {
  const travel = SessionConfig(
    topic: 'Viagem',
    mode: SessionMode.continuous,
    speechRate: SpeechRate.normal,
  );
  const free = SessionConfig(
    mode: SessionMode.continuous,
    speechRate: SpeechRate.normal,
  );

  test('período do dia', () {
    expect(timeOfDay(DateTime(2026, 1, 1, 8)), 'morning');
    expect(timeOfDay(DateTime(2026, 1, 1, 14)), 'afternoon');
    expect(timeOfDay(DateTime(2026, 1, 1, 21)), 'evening');
    expect(timeOfDay(DateTime(2026, 1, 1, 3)), 'evening');
  });

  test('pedido de abertura traz hora do dia e um ângulo do tema', () {
    final message =
        openingMessage(travel, now: DateTime(2026, 1, 1, 8), random: Random(1));

    expect(message, startsWith('[START]'));
    expect(message, contains('morning'));
    expect(message, contains('Angle for the first question:'));
  });

  test('aquecimento: as frases da última aula vão no pedido de abertura', () {
    final message = openingMessage(
      travel,
      now: DateTime(2026, 1, 1, 8),
      random: Random(1),
      reviewItems: [
        'I went to the park.',
        '  ',
        'She has two brothers.',
        'We like it.',
        'This one is cut.',
      ],
    );
    expect(message, contains('Review items'));
    expect(message, contains('"I went to the park."'));
    expect(message, contains('"She has two brothers."'));
    expect(message, contains('"We like it."'));
    // No máximo três (o aquecimento é curto), e frases vazias não entram.
    expect(message, isNot(contains('This one is cut.')));
    expect(message, isNot(contains('""')));
  });

  test('sem frases para revisar, o pedido não menciona aquecimento', () {
    final message = openingMessage(travel, random: Random(1));
    expect(message, isNot(contains('Review items')));
  });

  test('instruções ensinam a IA a fazer o aquecimento sem dizer "erro"', () {
    final text = conversationInstructions(
      const StudentProfile(
        targetLanguage: 'Inglês',
        cefrLevel: CefrLevel.a2,
        lastSessionConfig: SessionConfig(
            mode: SessionMode.continuous, speechRate: SpeechRate.normal),
      ),
      travel,
    );
    expect(text, contains('"Review items"'));
    expect(text, contains('never say the student made mistakes'));
  });

  test('ângulos variam entre sessões', () {
    final random = Random(42);
    final messages = {
      for (var i = 0; i < 20; i++) openingMessage(free, random: random),
    };

    expect(messages.length, greaterThan(1));
  });

  test('reserva no idioma da aula, com saudação e pergunta', () {
    final turn =
        fallbackOpening('Espanhol', now: DateTime(2026, 1, 1, 21), random: Random(0));

    expect(turn.text, contains('Buenas noches'));
    expect(turn.followUp, startsWith('¿'));
  });

  test('idioma desconhecido usa inglês', () {
    final turn = fallbackOpening('Klingon', now: DateTime(2026, 1, 1, 8));

    expect(turn.text, contains('Good morning'));
  });
}
