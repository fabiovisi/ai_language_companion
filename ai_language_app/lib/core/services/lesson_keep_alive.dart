import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

/// Comandos que vêm da notificação da aula.
enum LessonNotificationCommand { pause, resume, end }

/// Mantém a aula funcionando com a tela bloqueada ou o app em segundo plano.
///
/// No Android, um app comum perde o microfone quando sai da frente. Um
/// "serviço em primeiro plano" (com a notificação fixa "aula em andamento")
/// mantém o app vivo, com microfone e voz liberados. Ele só existe durante a
/// aula: começa quando a aula abre e termina quando ela fecha.
///
/// Nos outros sistemas (navegador, iPhone, testes), não faz nada.
class LessonKeepAlive {
  LessonKeepAlive({required this.onCommand});

  /// Chamado quando o aluno toca num botão da notificação.
  final void Function(LessonNotificationCommand command) onCommand;

  static const _serviceId = 7001;
  static const _pause = 'pause';
  static const _resume = 'resume';
  static const _end = 'end';

  static bool get _supported => !kIsWeb && Platform.isAndroid;

  static bool _initialized = false;
  bool _running = false;
  bool _listening = false;
  bool? _lastPaused;

  /// Prepara o serviço (uma vez, ao abrir o app).
  static void init() {
    if (!_supported || _initialized) return;
    try {
      // Canal da porta entre o serviço e a tela.
      FlutterForegroundTask.initCommunicationPort();
      FlutterForegroundTask.init(
        androidNotificationOptions: AndroidNotificationOptions(
          channelId: 'prosa_aula',
          channelName: 'Aula em andamento',
          channelDescription:
              'Mantém a aula funcionando com a tela bloqueada.',
          channelImportance: NotificationChannelImportance.LOW,
          priority: NotificationPriority.LOW,
        ),
        iosNotificationOptions: const IOSNotificationOptions(),
        foregroundTaskOptions: ForegroundTaskOptions(
          eventAction: ForegroundTaskEventAction.nothing(),
          // Impede o processador de dormir durante a aula.
          allowWakeLock: true,
          allowWifiLock: true,
          // Fechar o app pelo gerenciador de tarefas encerra o serviço.
          stopWithTask: true,
        ),
      );
      _initialized = true;
    } catch (_) {}
  }

  List<NotificationButton> _buttons(bool paused) => [
        NotificationButton(
            id: paused ? _resume : _pause,
            text: paused ? 'Continuar' : 'Pausar'),
        const NotificationButton(id: _end, text: 'Encerrar'),
      ];

  String _text(bool paused) => paused
      ? 'Aula pausada. Diga "continuar" ou toque em Continuar.'
      : 'A aula continua com a tela bloqueada.';

  void _onData(Object data) {
    switch (data) {
      case _pause:
        onCommand(LessonNotificationCommand.pause);
      case _resume:
        onCommand(LessonNotificationCommand.resume);
      case _end:
        onCommand(LessonNotificationCommand.end);
    }
  }

  /// Começa o serviço. Chamar com o app na frente (o Android só deixa abrir
  /// um serviço de microfone assim). Devolve false se não foi possível; a
  /// aula segue, só que sem proteção contra o bloqueio da tela.
  Future<bool> start() async {
    if (!_supported || _running) return _running;
    try {
      init();
      // Android 13 ou mais novo: sem esta permissão a notificação some.
      final permission = await FlutterForegroundTask.checkNotificationPermission();
      if (permission != NotificationPermission.granted) {
        await FlutterForegroundTask.requestNotificationPermission();
      }
      FlutterForegroundTask.addTaskDataCallback(_onData);
      _listening = true;
      final result = await FlutterForegroundTask.startService(
        serviceId: _serviceId,
        serviceTypes: [
          ForegroundServiceTypes.microphone,
          ForegroundServiceTypes.mediaPlayback,
        ],
        notificationTitle: 'Prosa · aula em andamento',
        notificationText: _text(false),
        notificationButtons: _buttons(false),
        callback: lessonServiceCallback,
      );
      _running = result is ServiceRequestSuccess;
      _lastPaused = false;
      if (!_running) _stopListening();
      return _running;
    } catch (_) {
      _stopListening();
      return false;
    }
  }

  /// Troca o texto e os botões da notificação (Pausar ↔ Continuar).
  Future<void> setPaused(bool paused) async {
    if (!_running || _lastPaused == paused) return;
    _lastPaused = paused;
    try {
      await FlutterForegroundTask.updateService(
        notificationText: _text(paused),
        notificationButtons: _buttons(paused),
      );
    } catch (_) {}
  }

  /// Encerra o serviço e tira a notificação.
  Future<void> stop() async {
    _stopListening();
    if (!_running) return;
    _running = false;
    try {
      await FlutterForegroundTask.stopService();
    } catch (_) {}
  }

  void _stopListening() {
    if (!_listening) return;
    _listening = false;
    FlutterForegroundTask.removeTaskDataCallback(_onData);
  }
}

/// Ponto de entrada do serviço (roda separado da tela). Ele só repassa os
/// toques da notificação para a tela da aula.
@pragma('vm:entry-point')
void lessonServiceCallback() {
  FlutterForegroundTask.setTaskHandler(_LessonTaskHandler());
}

class _LessonTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}

  @override
  void onNotificationButtonPressed(String id) =>
      FlutterForegroundTask.sendDataToMain(id);

  // Tocar na notificação traz a aula de volta para a frente.
  @override
  void onNotificationPressed() => FlutterForegroundTask.launchApp();
}
