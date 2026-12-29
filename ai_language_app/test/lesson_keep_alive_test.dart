import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/core/services/lesson_keep_alive.dart';

void main() {
  test('fora do Android o serviço da aula não faz nada e não quebra', () async {
    final commands = <LessonNotificationCommand>[];
    final keepAlive = LessonKeepAlive(onCommand: commands.add);
    LessonKeepAlive.init(); // sem efeito neste sistema
    expect(await keepAlive.start(), isFalse);
    await keepAlive.setPaused(true);
    await keepAlive.stop();
    expect(commands, isEmpty);
  });
}
