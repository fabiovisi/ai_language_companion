import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ai_language_app/app/app.dart';
import 'package:ai_language_app/core/storage/settings_controller.dart';
import 'package:ai_language_app/features/home/home_screen.dart';

void main() {
  test('saudação conforme a hora do dia', () {
    expect(greetingFor(DateTime(2026, 1, 1, 4)), 'Boa noite');
    expect(greetingFor(DateTime(2026, 1, 1, 5)), 'Bom dia');
    expect(greetingFor(DateTime(2026, 1, 1, 11, 59)), 'Bom dia');
    expect(greetingFor(DateTime(2026, 1, 1, 12)), 'Boa tarde');
    expect(greetingFor(DateTime(2026, 1, 1, 17, 59)), 'Boa tarde');
    expect(greetingFor(DateTime(2026, 1, 1, 18)), 'Boa noite');
  });

  test(
    'os temas são os mesmos que a IA conhece, com o tema livre primeiro',
    () {
      expect(homeTopics.first.name, freeTopicName);
      expect(homeTopics.map((t) => t.name).toSet().length, homeTopics.length);
      expect(
        homeTopics.map((t) => t.name),
        containsAll([
          'Apresentações pessoais',
          'Encontros sociais',
          'Viagem',
          'Compras e serviços',
          'Trabalho e networking',
          'Saúde e emergências',
          'Cultura e entretenimento',
        ]),
      );
    },
  );

  testWidgets('tocar num tema o escolhe; o tema livre volta a null', (
    tester,
  ) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const App());
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Vamos conversar?'), findsOneWidget);
    expect(find.text('Começar a conversar'), findsOneWidget);

    await tester.tap(find.text('Viagem'));
    await tester.pump();
    expect(appSettings.value.topic, 'Viagem');

    await tester.tap(find.text(freeTopicName));
    await tester.pump();
    expect(appSettings.value.topic, isNull);
  });
}
