import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/core/services/conversation_prompt.dart';
import 'package:ai_language_app/domain/models/student_profile.dart';

void main() {
  test('níveis A1 e A2 têm limites concretos de frase e estrutura', () {
    final a1 = levelGuide(CefrLevel.a1);
    final a2 = levelGuide(CefrLevel.a2);
    expect(a1, contains('at most 8 words'));
    expect(a1, contains('conditionals'));
    expect(a2, contains('at most 10 words'));
    expect(a1, isNot(equals(levelGuide(CefrLevel.b1))));
  });
}
