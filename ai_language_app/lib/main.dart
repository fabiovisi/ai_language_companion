import 'package:flutter/material.dart';
import 'app/app.dart';
import 'core/services/lesson_keep_alive.dart';
import 'core/storage/settings_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await appSettings.load(); // últimas escolhas guardadas no aparelho
  LessonKeepAlive.init(); // serviço que mantém a aula com a tela bloqueada
  runApp(const App());
}
