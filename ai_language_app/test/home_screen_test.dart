import 'dart:convert';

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
    expect(find.textContaining('Repetir frases'), findsOneWidget);

    await tester.tap(find.text('Viagem'));
    await tester.pump();
    expect(appSettings.value.topic, 'Viagem');

    await tester.tap(find.text(freeTopicName));
    await tester.pump();
    expect(appSettings.value.topic, isNull);
  });

  testWidgets('tela larga: duas colunas, com o progresso da semana', (
    tester,
  ) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.resetStatic();
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({
      'progress_v1': jsonEncode([
        {
          'date': DateTime.now().toIso8601String(),
          's': 1500,
          'a': 20,
          'c': 3,
          'w': 6,
          'l': 'Inglês',
        },
      ]),
    });
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const App());
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 100));

    // O progresso aparece depois da primeira aula.
    expect(find.text('Sua semana · últimos 7 dias'), findsOneWidget);
    expect(find.text('25'), findsOneWidget); // 1.500 s = 25 min
    expect(find.text('6'), findsOneWidget); // palavras novas

    // Em tela larga, os temas ficam numa coluna à direita do título.
    final titleX = tester.getTopLeft(find.text('Vamos conversar?')).dx;
    final topicsX = tester.getTopLeft(find.text('Sobre o que conversar?')).dx;
    expect(topicsX, greaterThan(titleX + 300));
    // O botão principal continua visível, sem rolar.
    final button = tester.getRect(find.text('Começar a conversar'));
    expect(button.bottom, lessThan(720));
  });

  testWidgets('tela estreita: uma coluna, com os temas abaixo da prática', (
    tester,
  ) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.resetStatic();
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const App());
    await tester.pump(const Duration(milliseconds: 100));

    final titleX = tester.getTopLeft(find.text('Vamos conversar?')).dx;
    final topicsX = tester.getTopLeft(find.text('Sobre o que conversar?')).dx;
    expect((topicsX - titleX).abs(), lessThan(40)); // mesma coluna
    // Sem aulas ainda, o cartão de progresso não aparece.
    expect(find.textContaining('Sua semana'), findsNothing);
  });
}
