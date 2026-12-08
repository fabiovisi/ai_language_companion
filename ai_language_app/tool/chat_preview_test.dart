// Gera imagens da tela da aula (celular e tablet) para conferir o visual sem
// abrir o app. Não faz parte dos testes normais. Rodar com:
//   flutter test tool/chat_preview_test.dart
// As imagens ficam em build/preview/.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/app/brand.dart';
import 'package:ai_language_app/domain/session/lesson_summary.dart';
import 'package:ai_language_app/features/home/home_screen.dart';
import 'package:ai_language_app/features/settings/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ai_language_app/domain/session/session_state.dart';
import 'package:ai_language_app/features/conversation/chat_widgets.dart';

Future<void> _loadFonts() async {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ??
      File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.path;
  final dir = '$flutterRoot/bin/cache/artifacts/material_fonts';
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      final bytes = File('$dir/$f').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }

  await load('MaterialIcons', ['materialicons-regular.otf']);
  // Fonte da marca, dos assets do app.
  final brand = FontLoader(Brand.font);
  for (final f in Directory('assets/fonts').listSync().whereType<File>()) {
    if (f.path.endsWith('.ttf')) {
      brand.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
  }
  await brand.load();
}

List<ChatMessage> _sample() {
  final tracker = LessonTracker()..start(DateTime(2026, 1, 1, 10));
  tracker.addAnswer();
  tracker.addAnswer();
  tracker.addCorrection('Yesterday I went to the beach.');
  tracker.addWords(['commute']);
  return [
    const ChatMessage(ChatKind.ai, 'Good morning! It is nice to talk to you.'),
    const ChatMessage(ChatKind.ai, 'Do you like going to the beach?'),
    const ChatMessage(ChatKind.user, 'Yes, I love surfing in the morning.'),
    const ChatMessage(ChatKind.ai,
        'Oh, I tried surfing once and fell off the board ten times!'),
    const ChatMessage(ChatKind.ai, 'Where did you learn to surf?'),
    const ChatMessage(ChatKind.user, 'I learn in Florianópolis last year.'),
    const ChatMessage(ChatKind.ai, 'Florianópolis sounds amazing! Can you say that again?'),
    const ChatMessage(ChatKind.correction,
        'Para falar do passado, use {learned}, e não {learn}. Tente dizer: {I learned in Florianópolis last year.}',
        hint: 'Diga a frase de novo, ou "repetir" para ouvir de novo.'),
    const ChatMessage(ChatKind.user, 'I learned in Florianópolis last year.'),
    const ChatMessage(ChatKind.command, 'Pausar a aula'),
    const ChatMessage(ChatKind.system,
        'Aula pausada. Diga "continuar" para voltar, ou "encerrar".'),
    const ChatMessage(ChatKind.help,
        'A palavra {commute} é o trajeto de casa para o trabalho.',
        sentence: 'How is your commute today?'),
    ChatMessage(ChatKind.summary, '',
        summary: tracker.summary(DateTime(2026, 1, 1, 10, 12))),
  ];
}

Future<void> _shot(WidgetTester tester, String name, Size size,
    {required SessionState state,
    ChatActivity activity = ChatActivity.none,
    double? progress,
    bool end = false}) async {
  // Lista invertida: abre no fim; end=false mostra o início.
  final scroll = ScrollController();
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  final key = GlobalKey();
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildAppTheme(),
    home: RepaintBoundary(
      key: key,
      child: ChatLayout(
        title: 'Inglês',
        subtitle: 'Básico · Viagem',
        messages: _sample(),
        controller: scroll,
        color: stateColor(state),
        activity: activity,
        progress: progress,
        note: state == SessionState.interval
            ? 'Diga "continuar" ou toque no círculo para seguir agora.'
            : null,
        leftButton: CornerButton(
            icon: Icons.pause_rounded, label: 'Pausar', onTap: () {}),
        rightButton: CornerButton(
            icon: Icons.close_rounded,
            label: 'Encerrar',
            color: ChatColors.error,
            onTap: () {}),
      ),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 600));
  if (!end) {
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('build/preview/$name.png')..createSync(recursive: true);
    file.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

// Faixa com o círculo em cada estado, em dois instantes (para ver o movimento).
Future<void> _orbs(WidgetTester tester) async {
  tester.view.physicalSize = const Size(900, 340) * 2;
  tester.view.devicePixelRatio = 2;
  const states = [
    ('Ouvindo', SessionState.listening),
    ('Falando', SessionState.aiSpeaking),
    ('Processando', SessionState.processing),
    ('Correção', SessionState.correcting),
    ('Intervalo', SessionState.interval),
    ('Pausado', SessionState.paused),
  ];
  final key = GlobalKey();
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildAppTheme(),
    home: RepaintBoundary(
      key: key,
      child: Material(
        color: ChatColors.background,
        child: ColoredBox(
        color: ChatColors.background,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (final row in [0, 1])
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final (label, state) in states)
                    Column(mainAxisSize: MainAxisSize.min, children: [
                      AiOrb(
                        key: ValueKey('$row$label'),
                        color: stateColor(state),
                        energy: orbMotion(state).energy,
                        pulse: orbMotion(state).pulse,
                        progress: state == SessionState.interval ? 0.6 : null,
                      ),
                      if (row == 1)
                        Text(label,
                            style: const TextStyle(
                                color: ChatColors.muted, fontSize: 12)),
                    ]),
                ],
              ),
          ],
        ),
      ),
      ),
    ),
  ));
  // Linha de cima e de baixo em instantes diferentes: a de baixo foi
  // recriada depois, então está noutra fase do movimento.
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('build/preview/circulos.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

// Imagem de uma tela inteira do app.
Future<void> _screen(
    WidgetTester tester, String name, Size size, Widget screen) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  final key = GlobalKey();
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildAppTheme(),
    home: RepaintBoundary(key: key, child: screen),
  ));
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('build/preview/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('prévia da tela da aula', (tester) async {
    await tester.runAsync(_loadFonts);
    await _shot(tester, 'celular_ouvindo', const Size(400, 860),
        state: SessionState.listening, activity: ChatActivity.userSpeaking, end: true);
    await _shot(tester, 'celular_falando', const Size(400, 860),
        state: SessionState.aiSpeaking, end: true);
    await _shot(tester, 'tablet_intervalo', const Size(800, 1200),
        state: SessionState.interval, progress: 0.6);
    await _orbs(tester);
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    await _screen(tester, 'home', const Size(400, 860), const HomeScreen());
    await _screen(
        tester, 'configuracoes', const Size(400, 860), const SettingsScreen());
    addTearDown(tester.view.reset);
  });
}
