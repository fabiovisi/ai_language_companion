import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/core/services/conversation_prompt.dart';
import 'package:ai_language_app/core/services/hesitation.dart';
import 'package:ai_language_app/core/services/speech_segments.dart';
import 'package:ai_language_app/domain/models/session_config.dart';
import 'package:ai_language_app/domain/models/student_profile.dart';

void main() {
  test('tira palavras repetidas de quem está pensando', () {
    expect(removeHesitations('I I went to the park'),
        (text: 'I went to the park', found: true));
    expect(removeHesitations('I went to the, the park.'),
        (text: 'I went to the park.', found: true));
    expect(removeHesitations('I I I think so'),
        (text: 'I think so', found: true));
    expect(removeHesitations('Yesterday I went I went to the beach'),
        (text: 'Yesterday I went to the beach', found: true));
  });

  test('não mexe em fala sem repetição nem em repetições de propósito', () {
    expect(removeHesitations('I went to the park'),
        (text: 'I went to the park', found: false));
    expect(removeHesitations('It was very very good'),
        (text: 'It was very very good', found: false));
    expect(removeHesitations('Bye bye!'), (text: 'Bye bye!', found: false));
  });

  test('a dica não tem palavras de outro idioma', () {
    expect(isNativeOnly(hesitationTip), isTrue);
  });

  test('a dica aparece na primeira vez e depois só a cada 4 falas', () {
    final coach = HesitationCoach();
    expect(coach.shouldTip(found: true), isTrue); // primeira
    expect(coach.shouldTip(found: true), isFalse); // 1 fala depois
    expect(coach.shouldTip(found: false), isFalse);
    expect(coach.shouldTip(found: true), isFalse); // 3 falas depois
    expect(coach.shouldTip(found: true), isTrue); // 4 falas depois
    expect(HesitationCoach().shouldTip(found: false), isFalse);
  });

  test('a IA não corrige frase longa nem hesitação', () {
    final text = conversationInstructions(
      const StudentProfile(
        targetLanguage: 'Inglês',
        cefrLevel: CefrLevel.a1,
        lastSessionConfig: SessionConfig(
            mode: SessionMode.continuous, speechRate: SpeechRate.normal),
      ),
      const SessionConfig(
          mode: SessionMode.continuous, speechRate: SpeechRate.normal),
    );
    expect(text, contains('apply ONLY to YOUR sentences'));
    expect(text, contains('Never correct hesitations'));
  });
}
