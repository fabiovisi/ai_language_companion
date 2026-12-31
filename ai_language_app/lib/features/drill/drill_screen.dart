import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../app/brand.dart';
import '../../core/permissions/permission_handler.dart';
import '../../core/services/conversation_service.dart';
import '../../core/services/cue_player.dart';
import '../../core/services/groq_limit.dart';
import '../../core/services/gemini_conversation_service.dart';
import '../../core/services/groq_conversation_service.dart';
import '../../core/services/lesson_keep_alive.dart';
import '../../core/services/mock_conversation_service.dart';
import '../../core/services/neural_tts_service.dart';
import '../../core/services/pronunciation_score.dart';
import '../../core/services/stt_service.dart';
import '../../core/services/voice_commands.dart';
import '../../core/services/voice_level.dart';
import '../../core/services/local_stt_service.dart';
import '../../core/services/stt_factory.dart';
import '../../core/storage/memory_store.dart';
import '../../core/storage/progress_store.dart';
import '../../core/storage/settings_controller.dart';
import '../../domain/models/cefr_level_labels.dart';
import '../../domain/models/language_locale.dart';
import '../../domain/models/native_language.dart';
import '../../domain/models/session_config.dart';
import '../../domain/models/student_profile.dart';
import '../../domain/session/session_state.dart';
import '../../domain/session/session_state_manager.dart';
import '../conversation/chat_widgets.dart';

/// Exercício de repetição: a IA diz uma frase, o aluno repete em voz alta, e o
/// app compara o que o reconhecimento entendeu com a frase (nota de clareza).
/// Se a nota ficar baixa, a frase é repetida mais devagar, uma vez.
///
/// Comandos de voz: "repetir" (ouvir de novo), "próxima" (pular), "pausa" e
/// "encerrar". Ao fim, as frases mais fracas ficam guardadas para o
/// aquecimento da próxima aula.
class DrillScreen extends StatefulWidget {
  const DrillScreen({super.key});

  @override
  State<DrillScreen> createState() => _DrillScreenState();
}

/// Como terminou uma tentativa: com a frase resolvida, ou interrompida por
/// pausa ou encerramento.
enum _Outcome { done, interrupted }

class _DrillResult {
  final DrillPhrase phrase;
  final int percent; // a melhor nota entre as tentativas
  const _DrillResult(this.phrase, this.percent);
}

class _DrillScreenState extends State<DrillScreen> {
  static const _phraseCount = 6;
  // Abaixo disto, a frase vai para a revisão da próxima aula.
  static const _weakBelow = 70;

  final _sessionManager = SessionStateManager();
  late final _keepAlive = LessonKeepAlive(onCommand: _onNotificationCommand);
  final _permissionHandler = AppPermissionHandler();
  final SttService _stt = createSttService();
  final _tts = NeuralTtsService();
  final _cues = CuePlayer();
  final ConversationService _conversation = GroqConversationService.isConfigured
      ? GroqConversationService()
      : GeminiConversationService.isConfigured
          ? GeminiConversationService()
          : MockConversationService();

  StudentProfile? _profile;
  SessionConfig? _config;
  SessionState? _previousState;

  final _messages = <ChatMessage>[];
  final _chatScroll = ScrollController();
  final _results = <_DrillResult>[];
  final _clock = Stopwatch(); // tempo de exercício, sem as pausas

  bool _running = false; // o exercício já começou
  bool _ending = false;
  bool _recorded = false;

  StudentProfile get _studentProfile =>
      _profile ?? appSettings.value.toStudentProfile();
  SessionConfig get _sessionConfig =>
      _config ?? appSettings.value.toSessionConfig();
  String get _language => _studentProfile.targetLanguage;
  String get _localeId => localeIdFor(_language);
  SpeechRate get _rate => _sessionConfig.speechRate;
  SpeechRate get _slowerRate =>
      _rate == SpeechRate.normal ? SpeechRate.slow : SpeechRate.verySlow;
  String get _nativeLocale => nativeLanguage.localeId;

  bool get _stopped =>
      !mounted ||
      _sessionManager.state == SessionState.paused ||
      _sessionManager.state == SessionState.ended;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_profile == null) {
      final args = ModalRoute.of(context)?.settings.arguments;
      if (args is (StudentProfile, SessionConfig)) {
        _profile = args.$1;
        _config = args.$2;
      }
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(WakelockPlus.enable().catchError((_) {}));
    _sessionManager.addListener(_onStateChanged);
    _prepare();
  }

  @override
  void dispose() {
    _stt.cancel();
    _tts.stop();
    unawaited(_cues.dispose());
    voiceLevel.value = 0;
    unawaited(WakelockPlus.disable().catchError((_) {}));
    _recordProgress(); // saiu sem terminar: o que foi feito conta
    unawaited(_keepAlive.stop());
    _sessionManager.removeListener(_onStateChanged);
    _sessionManager.dispose();
    _chatScroll.dispose();
    super.dispose();
  }

  // — Estados, permissão e botões —

  void _onStateChanged() {
    final state = _sessionManager.state;
    final previous = _previousState;
    _previousState = state;
    unawaited(_keepAlive.setPaused(state == SessionState.paused));
    // Parada imediata ao pausar ou encerrar.
    if ((state == SessionState.paused || state == SessionState.ended) &&
        previous != state) {
      _tts.stop();
      _stt.cancel();
      _clock.stop();
    }
    // Saiu da pausa (botão ou voz): para o microfone da pausa e volta o tempo.
    if (previous == SessionState.paused && state != SessionState.paused) {
      _tts.stop();
      _stt.cancel();
      if (!_ending) _clock.start();
    }
    if (state == SessionState.ready && !_running) {
      _running = true;
      unawaited(_run());
    }
  }

  Future<void> _prepare() async {
    if (kDebugMode) {
      unawaited(_keepAlive.start());
      _sessionManager.transition(SessionState.ready);
      return;
    }
    final granted = await _permissionHandler.requestMicrophone();
    if (!mounted) return;
    if (granted) {
      await _keepAlive.start();
      if (!mounted) return;
      _sessionManager.transition(SessionState.ready);
    } else {
      _sessionManager.transition(SessionState.noPermission);
    }
  }

  void _pause() => _sessionManager.transition(SessionState.paused);

  void _resume() {
    if (_sessionManager.state == SessionState.paused) {
      _sessionManager.transition(SessionState.ready);
    }
  }

  void _onNotificationCommand(LessonNotificationCommand command) {
    if (!mounted) return;
    switch (command) {
      case LessonNotificationCommand.pause:
        if (_running && !_ending) _pause();
      case LessonNotificationCommand.resume:
        _resume();
      case LessonNotificationCommand.end:
        unawaited(_finish());
    }
  }

  void _addMessage(ChatMessage message) {
    if (!mounted) return;
    setState(() => _messages.add(message));
  }

  // Fala um texto no idioma nativo (explicações e avisos).
  Future<void> _say(String text) async {
    if (_stopped) return;
    _sessionManager.transition(SessionState.aiSpeaking);
    await _tts.speak(text, rate: _rate, localeId: _nativeLocale);
  }

  // — O exercício —

  Future<void> _run() async {
    _sessionManager.transition(SessionState.preparing);
    // Carrega o modelo de reconhecimento enquanto a IA cria as frases.
    final stt = _stt;
    if (stt is LocalSttService) unawaited(stt.warmUp());
    final phrases = await _conversation.generatePhrases(
      profile: _studentProfile,
      config: _sessionConfig,
      count: _phraseCount,
    );
    if (!mounted || _ending) return;
    _clock.start();
    _addMessage(ChatMessage(
        ChatKind.system, 'Repetir frases · ${phrases.length} frases'));
    await _say('Vou dizer uma frase, sem mostrar o texto. Ouça e repita. Diga "próxima" para pular, '
        'ou "repetir" para ouvir de novo.');

    var i = 0;
    while (i < phrases.length && mounted && !_ending) {
      final outcome = await _practice(phrases[i], i + 1, phrases.length);
      if (!mounted || _ending) break;
      if (outcome == _Outcome.interrupted) {
        await _awaitResume(); // pausa: ao voltar, repete a mesma frase
        continue;
      }
      i++;
    }
    if (mounted && !_ending) await _finish();
  }

  // Uma frase: fala, escuta, nota. Se a nota for baixa, tenta de novo (uma
  // vez), mais devagar.
  Future<_Outcome> _practice(DrillPhrase phrase, int n, int total) async {
    _addMessage(ChatMessage(ChatKind.system, 'Frase $n de $total'));
    // A frase fica escondida: o aluno precisa ouvir e repetir de memória. O
    // texto e a tradução aparecem depois da primeira tentativa (ou ao pular).
    var revealed = false;
    void reveal() {
      if (revealed) return;
      revealed = true;
      _addMessage(ChatMessage(ChatKind.ai, phrase.text));
      if (phrase.meaning != null) {
        _addMessage(ChatMessage(ChatKind.system, phrase.meaning!));
      }
    }

    var attempt = 0, silences = 0, best = -1;

    while (true) {
      if (_stopped) return _Outcome.interrupted;
      _sessionManager.transition(SessionState.aiSpeaking);
      await _tts.speak(phrase.text,
          rate: attempt == 0 ? _rate : _slowerRate, localeId: _localeId);
      if (_stopped) return _Outcome.interrupted;

      _sessionManager.transition(SessionState.listening);
      await _cues.play(Cue.listen); // avisa: pode falar
      if (_stopped) return _Outcome.interrupted;
      final heard = await _stt.recognize(localeId: _localeId);
      if (_stopped) return _Outcome.interrupted;
      unawaited(_cues.play(Cue.heard));
      final text = heard.transcript.trim();

      // Sem fala por causa do limite gratuito do Groq: avisa e pausa.
      if (text.isEmpty &&
          GroqLimit.instance.active &&
          isGroqLimitError(_stt.lastError)) {
        _addMessage(ChatMessage(ChatKind.system, GroqLimit.instance.message));
        await _say(GroqLimit.instance.message);
        if (!mounted) return _Outcome.interrupted;
        _pause();
        return _Outcome.interrupted;
      }

      final command = detectCommand(text, allowed: const {
        VoiceCommand.pause,
        VoiceCommand.end,
        VoiceCommand.repeatInstruction,
        VoiceCommand.next,
      });
      if (command != null) {
        _addMessage(ChatMessage(ChatKind.command, commandLabel(command)));
      }
      switch (command) {
        case VoiceCommand.pause:
          _pause();
          return _Outcome.interrupted;
        case VoiceCommand.end:
          await _finish();
          return _Outcome.interrupted;
        case VoiceCommand.repeatInstruction:
          continue; // ouve a frase de novo, sem contar como tentativa
        case VoiceCommand.next:
          reveal();
          return _Outcome.done; // pulou: sem nota
        default:
          break;
      }

      if (text.isEmpty) {
        silences++;
        if (silences >= 2) {
          reveal();
          return _Outcome.done; // sem resposta: segue
        }
        await _say('Não ouvi. Vamos de novo.');
        continue;
      }

      _sessionManager.transition(SessionState.processing);
      final score = scoreRepetition(phrase.text, text);
      best = math.max(best, score.percent);
      attempt++;
      final good = score.level == RepetitionLevel.excellent ||
          score.level == RepetitionLevel.good;
      final retry = !good && attempt < 2;

      _addMessage(ChatMessage(ChatKind.user, text));
      reveal();
      _addMessage(ChatMessage(
        ChatKind.result,
        switch (score.level) {
          RepetitionLevel.excellent => 'Excelente!',
          RepetitionLevel.good => 'Muito bom!',
          RepetitionLevel.almost => 'Quase lá.',
          RepetitionLevel.again => 'Vamos tentar de novo.',
        },
        score: score.percent,
        hint: score.toPractice.isEmpty
            ? null
            : 'Para treinar: ${score.toPractice.join(', ')}',
      ));
      await _feedback(score, retry: retry);
      if (_stopped) return _Outcome.interrupted;

      if (good || !retry) {
        _results.add(_DrillResult(phrase, best));
        return _Outcome.done;
      }
    }
  }

  // O que a IA diz depois de cada tentativa (em português), e as palavras para
  // treinar, ditas na voz do idioma da aula.
  Future<void> _feedback(RepetitionScore score, {required bool retry}) async {
    final line = switch (score.level) {
      RepetitionLevel.excellent => 'Excelente!',
      RepetitionLevel.good => 'Muito bom!',
      _ => retry
          ? 'Quase lá. Vamos de novo, mais devagar.'
          : 'Tudo bem. Vamos para a próxima.',
    };
    await _say(line);
    if (_stopped || score.level == RepetitionLevel.excellent) return;
    final words = score.toPractice.take(3).toList();
    if (words.isEmpty || !retry) return;
    await _tts.speak('Atenção a', rate: _rate, localeId: _nativeLocale);
    for (final word in words) {
      if (_stopped) return;
      await _tts.speak(word, rate: _slowerRate, localeId: _localeId);
    }
  }

  // Pausado: espera "continuar" (ou o botão) ou "encerrar".
  Future<void> _awaitResume() async {
    _addMessage(const ChatMessage(ChatKind.system, 'Exercício pausado'));
    await _tts.speak(
        'Exercício pausado. Diga "continuar" para voltar, ou "encerrar".',
        rate: _rate,
        localeId: _nativeLocale);
    while (mounted &&
        !_ending &&
        _sessionManager.state == SessionState.paused) {
      final result = await _stt.recognize(localeId: _localeId);
      if (!mounted || _sessionManager.state != SessionState.paused) return;
      final command = detectCommand(result.transcript,
          allowed: const {VoiceCommand.resume, VoiceCommand.end});
      if (command == VoiceCommand.resume) {
        _resume();
        return;
      }
      if (command == VoiceCommand.end) {
        await _finish();
        return;
      }
      // Se a escuta falhar na hora, espera um pouco em vez de repetir sem parar.
      if (result.transcript.isEmpty) {
        await Future.delayed(const Duration(milliseconds: 600));
      }
    }
  }

  // — Fim e registro —

  int get _average => _results.isEmpty
      ? 0
      : (_results.fold<int>(0, (sum, r) => sum + r.percent) / _results.length)
          .round();

  List<_DrillResult> get _weak =>
      [for (final r in _results) if (r.percent < _weakBelow) r];

  Future<void> _finish() async {
    if (_ending) return;
    _ending = true;
    _clock.stop();
    _sessionManager.transition(SessionState.ended); // para voz e microfone
    _recordProgress();

    if (_results.isEmpty) {
      _addMessage(const ChatMessage(
          ChatKind.system, 'Nenhuma frase repetida desta vez.'));
    } else {
      final weak = _weak;
      _addMessage(ChatMessage(
        ChatKind.result,
        'de clareza em média, em ${_results.length} '
        '${_results.length == 1 ? 'frase' : 'frases'}',
        score: _average,
        hint: weak.isEmpty
            ? 'Todas as frases ficaram claras.'
            : 'Para treinar de novo: '
                '${weak.map((r) => r.phrase.text).take(3).join(' · ')}',
      ));
      if (mounted) {
        await _tts.speak(
            'Fim do exercício. Sua clareza média foi $_average por cento.',
            rate: _rate,
            localeId: _nativeLocale);
      }
    }
    if (!mounted) return;
    await Future.delayed(const Duration(seconds: 2));
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  // Guarda o exercício no progresso e as frases fracas para o aquecimento da
  // próxima aula. Uma vez só; exercício sem nenhuma frase não conta.
  void _recordProgress() {
    if (_recorded) return;
    _recorded = true;
    if (_results.isEmpty) return;
    final weak = _weak;
    if (weak.isNotEmpty) {
      unawaited(studentMemory.saveReviewItems(
          _language, [for (final r in weak.take(3)) r.phrase.text]));
    }
    unawaited(progressStore.record(LessonRecord(
      date: DateTime.now(),
      seconds: _clock.elapsed.inSeconds,
      answers: _results.length,
      corrections: weak.length,
      words: 0,
      language: _language,
    )));
  }

  // — Tela —

  ChatActivity _activity(SessionState state) => switch (state) {
        SessionState.processing ||
        SessionState.preparing =>
          ChatActivity.aiThinking,
        SessionState.listening => ChatActivity.userSpeaking,
        _ => ChatActivity.none,
      };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _sessionManager,
      builder: (context, _) {
        final state = _sessionManager.state;
        final paused = state == SessionState.paused;
        final active = state == SessionState.aiSpeaking ||
            state == SessionState.listening ||
            state == SessionState.processing ||
            state == SessionState.ready;
        return ChatLayout(
          title: _language,
          subtitle: 'Repetir frases · ${_studentProfile.cefrLevel.label}',
          messages: _messages,
          controller: _chatScroll,
          color: stateColor(state),
          motion: orbMotion(state),
          level: voiceLevel,
          activity: _activity(state),
          note: GroqLimit.instance.active && _stt.engineName != 'No aparelho'
              ? GroqLimit.instance.notice.value
              : paused
                  ? 'Pausado · diga "continuar" para voltar'
                  : null,
          placeholder: state == SessionState.noPermission
              ? _NoMicrophone(onRetry: _prepare)
              : null,
          leftButton: CornerButton(
            icon: paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
            label: paused ? 'Continuar' : 'Pausar',
            onTap: _ending
                ? null
                : active
                    ? _pause
                    : paused
                        ? _resume
                        : null,
          ),
          rightButton: CornerButton(
            icon: Icons.close_rounded,
            label: 'Encerrar',
            color: ChatColors.error,
            onTap: _ending || (!active && !paused)
                ? null
                : () => unawaited(_finish()),
          ),
        );
      },
    );
  }
}

class _NoMicrophone extends StatelessWidget {
  final VoidCallback onRetry;
  const _NoMicrophone({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.mic_off_rounded,
                size: 56, color: ChatColors.error),
            const SizedBox(height: Space.l),
            const Text(
              'O microfone é necessário para o exercício.',
              textAlign: TextAlign.center,
              style: AppText.body,
            ),
            const SizedBox(height: Space.l),
            ElevatedButton(
              onPressed: onRetry,
              child: const Text('Permitir microfone'),
            ),
          ],
        ),
      ),
    );
  }
}
