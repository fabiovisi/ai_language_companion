import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../domain/models/cefr_level_labels.dart';
import '../../domain/models/language_locale.dart';
import '../../domain/models/session_config.dart';
import '../../domain/models/student_profile.dart';
import '../../domain/session/lesson_summary.dart';
import '../../domain/session/session_state.dart';
import '../../domain/session/session_state_manager.dart';
import '../../core/debug/debug_settings.dart';
import '../../core/permissions/permission_handler.dart';
import '../../core/storage/memory_store.dart';
import '../../core/storage/progress_store.dart';
import '../../core/storage/settings_controller.dart';
import '../../core/services/local_stt_service.dart';
import '../../core/services/stt_factory.dart';
import '../../domain/models/native_language.dart';
import '../../core/services/stt_service.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/services/cue_player.dart';
import '../../core/services/hesitation.dart';
import '../../core/services/groq_limit.dart';
import '../../core/services/neural_tts_service.dart';
import '../../core/services/voice_level.dart';
import '../../core/services/lesson_keep_alive.dart';
import '../../core/services/conversation_prompt.dart' show previousLessonText;
import '../../core/services/conversation_service.dart';
import '../../core/services/gemini_conversation_service.dart';
import '../../core/services/groq_conversation_service.dart';
import '../../core/services/mock_conversation_service.dart';
import '../../core/services/speech_segments.dart';
import '../../core/services/voice_commands.dart';
import '../../domain/pedagogy/cefr_rules.dart';
import 'chat_widgets.dart';

class ConversationScreen extends StatefulWidget {
  const ConversationScreen({super.key});

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  final _sessionManager = SessionStateManager();
  // Mantém a aula viva com a tela bloqueada (notificação com Pausar/Encerrar).
  late final _keepAlive = LessonKeepAlive(onCommand: _onNotificationCommand);
  final _permissionHandler = AppPermissionHandler();
  // Whisper (identifica o idioma falado) quando há chave do Groq;
  // senão, o reconhecimento do navegador ou do aparelho.
  final SttService _stt = createSttService();
  // Voz neural do aparelho quando houver o pacote; senão, a voz do sistema.
  final _tts = NeuralTtsService();
  final _cues = CuePlayer();
  // Posição do balão da última fala do aluno, para pôr a avaliação depois que
  // a IA responde. Null: a última fala não virou balão (silêncio, comando).
  int? _lastUserIndex;
  // A forma certa da correção em andamento, para avaliar a nova tentativa.
  String _currentCorrectForm = '';
  // IA real conforme a chave informada no comando de execução:
  // Groq, senão Gemini, senão mock.
  final ConversationService _conversation = GroqConversationService.isConfigured
      ? GroqConversationService()
      : GeminiConversationService.isConfigured
          ? GeminiConversationService()
          : MockConversationService();

  StudentProfile? _profile;
  SessionConfig? _config;
  String _lastAiText = '';
  String _instructionPt = '';
  bool _cycleRunning = false;

  // Nova pergunta da IA, falada depois do retorno e de uma pausa.
  String? _pendingFollowUp;
  bool _followUpSlower = false; // o aluno pediu para falar mais devagar
  bool _lastAiIsHelp = false; // a próxima fala é resposta a um pedido de ajuda

  // Última fala da IA no idioma da aula (a frase sobre a qual o aluno pede ajuda).
  String? _lastAiTargetText;

  // Cartão de ajuda exibido durante e depois da explicação.
  String? _helpSentence;

  // Pausa entre o retorno da IA e a nova pergunta (modo contínuo, em teste).
  // No modo intervalado, depois de um comentário sobre a resposta do aluno,
  // vale o tempo escolhido (com contagem na tela); na abertura e na ajuda,
  // sempre 2 s.
  static const _followUpPause = Duration(seconds: 2);

  // A próxima pergunta usa o intervalo do modo intervalado.
  bool _followUpSpaced = false;
  // Pausa no meio do intervalo: ao retomar, vai direto à pergunta.
  bool _skipInterval = false;
  // Intervalo em andamento e segundos restantes (para a contagem na tela).
  Completer<void>? _intervalDone;
  final _intervalRemaining = ValueNotifier<int>(0);

  // Última fala reconhecida e motivo técnico da última falha do STT.
  SttResult? _lastHeard;
  // A última fala foi um comando: texto em português para o balão "Você".
  String? _heardCommand;
  // Instrução de correção reescrita em português (ver _ensureNativeInstruction).
  String? _rewrittenInstruction;
  String? _instructionStatus; // só no debug
  String? _lastSttError;
  String? _lastSttDebug; // medidas da escuta (ex.: volume), só no debug

  // Correção por voz: etapa atual (permite retomar depois de uma pausa).
  bool _inCorrection = false;
  _CorrectionStage _correctionStage = _CorrectionStage.reaction;
  String _correctionReaction = '';
  // A1-B2: a correção em blocos (explicação, frase dita, frase certa).
  ({String explanation, String said, String correct})? _correctionBlocks;
  int _correctionSilences = 0;

  // Pausa por voz e parada imediata.
  SessionState? _previousState;
  bool _pauseListening = false;

  // Memória do aluno: carregada no início da aula e atualizada pela IA a
  // cada [_memoryEvery] falas e no fim da aula.
  static const _memoryEvery = 4;
  String? _memory;
  int _turnsSinceMemory = 0;
  bool _memoryUpdating = false;
  String? _memoryStatus; // só no debug
  // Assunto desta aula até agora (nota da IA), para retomar na próxima aula.
  String? _lessonNote;
  String? _openingStatus; // só no debug: se a saudação retomou a aula anterior

  // Resumo da aula: o que aconteceu, para mostrar e falar no fim.
  final _tracker = LessonTracker();
  bool _ending = false; // encerramento em andamento (resumo e despedida)
  bool _progressRecorded = false; // a aula já entrou no histórico

  // Conversa na tela, no formato de mensageiro.
  final _messages = <ChatMessage>[];
  final _chatScroll = ScrollController();

  void _addMessage(ChatMessage message) {
    if (!mounted) return;
    // Ao retomar depois de uma pausa, a última fala é repetida: não duplica.
    final last = _messages.lastWhere(
        (m) => m.kind != ChatKind.system && m.kind != ChatKind.command,
        orElse: () => const ChatMessage(ChatKind.system, ''));
    if (last.sameAs(message)) return;
    setState(() => _messages.add(message));
  }

  // A fala do aluno foi um comando: o balão mostra o comando em português.
  void _replaceLastUserMessage(ChatMessage message) {
    if (!mounted) return;
    setState(() {
      if (_messages.isNotEmpty && _messages.last.fromUser) {
        _messages[_messages.length - 1] = message;
      } else {
        _messages.add(message);
      }
    });
  }


  // Código do idioma da aula para STT e TTS (ex.: 'en_US').
  String get _localeId =>
      localeIdFor((_profile ?? _defaultProfile).targetLanguage);

  // Idioma da instrução de correção: português até B2; idioma alvo em C1-C2.
  /// A1-B2: as instruções de correção são em português.
  bool get _nativeInstructions =>
      _instructionLocaleId == nativeLanguage.localeId;

  String get _instructionLocaleId =>
      CefrRules.instructionLanguage((_profile ?? _defaultProfile).cefrLevel) ==
              InstructionLanguage.portuguese
          ? nativeLanguage.localeId
          : _localeId;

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
    // A tela não apaga nem bloqueia durante a aula (só voz, sem toques).
    unawaited(WakelockPlus.enable().catchError((_) {}));
    _sessionManager.addListener(_onStateChanged);
    GroqLimit.instance.notice.addListener(_onLimitChanged);
    // Treinando a escuta (texto escondido): a IA faz mais perguntas de
    // compreensão.
    _applyListeningFocus();
    appSettings.addListener(_applyListeningFocus);
    _prepare();
  }

  void _onStateChanged() {
    final state = _sessionManager.state;
    final previous = _previousState;
    _previousState = state;
    // Notificação: Pausar ↔ Continuar conforme o estado da aula.
    unawaited(_keepAlive.setPaused(state == SessionState.paused));

    // Parada imediata: ao pausar ou encerrar (por voz ou pelo botão), a voz e
    // o microfone param na hora.
    if ((state == SessionState.paused || state == SessionState.ended) &&
        previous != state) {
      _tts.stop();
      _stt.cancel();
    }
    // Pausa no meio do intervalo: ao retomar, a pergunta vem sem nova espera.
    if (state == SessionState.paused && previous == SessionState.interval) {
      _skipInterval = true;
    }
    // O tempo pausado não conta no resumo da aula.
    if (state == SessionState.paused && previous != state) {
      _tracker.pause(DateTime.now());
    }
    if (previous == SessionState.paused && state != SessionState.paused) {
      _tracker.resume(DateTime.now());
    }
    // Saiu da pausa (ex.: botão "Retomar"): para a escuta do "continuar" e o
    // aviso da pausa.
    if (previous == SessionState.paused && state != SessionState.paused) {
      _tts.stop();
      _stt.cancel();
    }

    // Fim da aula: guarda o que ainda não entrou na memória.
    if (state == SessionState.ended && previous != state) {
      unawaited(_refreshMemory());
    }

    if (state == SessionState.ready && !_cycleRunning) {
      _runCycle();
    }
  }

  // — Memória do aluno —

  String get _language => (_profile ?? _defaultProfile).targetLanguage;

  // Conta as falas do aluno; a cada 4, atualiza a memória em segundo plano.
  // Também conta a fala para o resumo da aula.
  void _countTurnForMemory(SttResult heard) {
    if (heard.transcript.isEmpty) return;
    _tracker.addAnswer();
    _turnsSinceMemory++;
    if (_turnsSinceMemory >= _memoryEvery) unawaited(_refreshMemory());
  }

  Future<void> _refreshMemory() async {
    if (_memoryUpdating || _turnsSinceMemory == 0) return;
    _memoryUpdating = true;
    _turnsSinceMemory = 0;
    try {
      final result = await _conversation.updateMemory(
          previous: _memory,
          profile: _profile ?? _defaultProfile,
          lessonNote: _lessonNote);
      if (result == null) {
        _memoryStatus = 'não atualizada';
        return;
      }
      // Apagada nas Configurações enquanto a atualização rodava: não grava
      // de novo a memória antiga.
      if (_memory != null && await studentMemory.load(_language) == null) {
        _memoryStatus = 'apagada pelo aluno';
        _memory = null;
        _lessonNote = null;
        _conversation.memory = null;
        return;
      }
      final updated = result.memory;
      _memory = updated;
      _conversation.memory = updated;
      await studentMemory.save(_language, updated);
      // Assunto desta aula: substitui o da aula anterior, para retomar na
      // próxima.
      final note = result.lessonNote;
      if (note != null) {
        _lessonNote = note;
        await studentMemory.saveLastLesson(_language, note);
      }
      final items = updated.split('\n').where((l) => l.trim().isNotEmpty);
      _memoryStatus = 'atualizada (${items.length} itens)';
    } finally {
      _memoryUpdating = false;
    }
  }

  void _applyListeningFocus() {
    _conversation.comprehensionFocus = appSettings.value.hideAiText;
  }

  // Botões da notificação da aula (tela bloqueada ou app em segundo plano).
  void _onNotificationCommand(LessonNotificationCommand command) {
    if (!mounted) return;
    final state = _sessionManager.state;
    switch (command) {
      case LessonNotificationCommand.pause:
        final active = state == SessionState.ready ||
            state == SessionState.aiSpeaking ||
            state == SessionState.listening ||
            state == SessionState.processing ||
            state == SessionState.correcting ||
            state == SessionState.interval;
        if (active) _sessionManager.transition(SessionState.paused);
      case LessonNotificationCommand.resume:
        if (state == SessionState.paused) _resumeSession();
      case LessonNotificationCommand.end:
        unawaited(_endSession());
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
      // O serviço só pode começar com o app na frente: é agora.
      await _keepAlive.start();
      if (!mounted) return;
      _sessionManager.transition(SessionState.ready);
    } else {
      _sessionManager.transition(SessionState.noPermission);
    }
  }

  Future<void> _runCycle() async {
    _cycleRunning = true;

    while (mounted && !_shouldStop()) {
      // Correção em andamento (também ao retomar depois de uma pausa).
      if (_inCorrection) {
        await _runCorrection();
        continue;
      }

      // 0. Abertura: saudação e primeira pergunta pedidas à IA
      // (hora do dia, tema e nível), com reserva fixa no idioma da aula.
      if (_lastAiText.isEmpty) {
        _sessionManager.transition(SessionState.preparing);
        // Carrega as vozes neurais enquanto a IA prepara a saudação.
        _tts.warmUp([_localeId, nativeLanguage.localeId]);
        // E o modelo de reconhecimento, para a primeira fala não demorar.
        final stt = _stt;
        if (stt is LocalSttService) {
          unawaited(stt.warmUp(localeId: _localeId));
        }
        // Memória do aluno neste idioma (aulas anteriores).
        _memory = await studentMemory.load(_language);
        _conversation.memory = _memory;
        // Assunto da aula anterior (até 14 dias), para a saudação retomar.
        final last = await studentMemory.loadLastLesson(_language);
        final previousLesson = previousLessonText(last?.note, last?.date);
        // Frases que o aluno errou na última aula: aquecimento no começo.
        final reviewItems = await studentMemory.loadReviewItems(_language);
        _openingStatus =
            (previousLesson == null
                ? 'sem aula anterior para retomar'
                : 'retomando ($previousLesson)') +
            (reviewItems.isEmpty
                ? ''
                : ' · aquecimento com ${reviewItems.length} frase(s)');
        _tracker.start(DateTime.now()); // início da aula, para o resumo
        if (_shouldStop()) break;
        final opening = await _conversation.startConversation(
          profile: _profile ?? _defaultProfile,
          config: _config ?? _defaultConfig,
          previousLesson: previousLesson,
          reviewItems: reviewItems,
        );
        if (_shouldStop()) break;
        _lastAiText = opening.text;
        _pendingFollowUp = opening.followUp;
      }

      // 1. IA fala. A resposta a um pedido de ajuda usa a voz do idioma
      // nativo, com as palavras entre chaves na voz do idioma da aula.
      // Ao retomar depois de uma pausa, a última fala é repetida.
      _addMessage(_lastAiIsHelp
          ? ChatMessage(ChatKind.help, _lastAiText, sentence: _helpSentence)
          : ChatMessage(ChatKind.ai, _lastAiText));
      _sessionManager.transition(SessionState.aiSpeaking);
      if (_lastAiIsHelp) {
        await _speakMixed(_lastAiText);
      } else {
        _lastAiTargetText = _lastAiText;
        await _tts.speak(_lastAiText, rate: _rate, localeId: _localeId);
      }
      if (_shouldStop()) break;
      _lastAiIsHelp = false;

      // 1b. Pausa e nova pergunta, quando a IA deu um retorno antes
      // (mais devagar, se o aluno pediu). A pergunta só é descartada depois
      // de falada, para não se perder se a aula for pausada no meio.
      final followUp = _pendingFollowUp;
      final slower = _followUpSlower;
      if (followUp != null && followUp.isNotEmpty) {
        final spaced = _followUpSpaced &&
            !_skipInterval &&
            (_config?.mode ?? SessionMode.continuous) == SessionMode.spaced;
        _skipInterval = false;
        if (spaced) {
          await _runInterval(_config!.spacedInterval);
        } else {
          await Future.delayed(_followUpPause);
        }
        if (_shouldStop()) break;
        _lastAiText = followUp;
        _lastAiTargetText = followUp;
        _pendingFollowUp = null;
        _followUpSlower = false;
        _followUpSpaced = false;
        _addMessage(ChatMessage(ChatKind.ai, followUp));
        _sessionManager.transition(SessionState.aiSpeaking);
        await _tts.speak(followUp,
            rate: slower ? _slowerRate : _rate, localeId: _localeId);
        if (_shouldStop()) break;
      } else {
        _pendingFollowUp = null;
        _followUpSlower = false;
        _followUpSpaced = false;
      }

      // 2. Ouve o aluno
      _sessionManager.transition(SessionState.listening);
      await _cues.play(Cue.listen); // avisa: pode falar
      if (_shouldStop()) break;
      final sttResult = await _stt.recognize(localeId: _localeId);
      if (_shouldStop()) break;
      unawaited(_cues.play(Cue.heard));
      _rememberHeard(sttResult);
      if (await _handleControlCommand(sttResult)) break;

      // 3. Processa. A IA reconhece pelo sentido se é um pedido de ajuda.
      _sessionManager.transition(SessionState.processing);
      // Repetições de quem está pensando não vão à IA (não são erro).
      final utterance = removeHesitations(sttResult.transcript);
      final aiTurn = await _conversation.sendTurn(
        userUtterance: utterance.text,
        profile: _profile ?? _defaultProfile,
        config: _config ?? _defaultConfig,
      );
      if (_shouldStop()) break;
      // Pedido para encerrar ou pausar reconhecido pela IA.
      if (await _handleAiCommand(aiTurn)) break;
      _markUtterance(aiTurn, hesitation: utterance.found);
      _countTurnForMemory(sttResult);

      // 4. Erro: começa a correção (próxima volta do ciclo).
      if (aiTurn.hasCorrection) {
        await _ensureNativeInstruction(aiTurn);
        if (_shouldStop()) break;
        _startCorrection(aiTurn);
      } else {
        _setNextTurn(aiTurn);
      }
    }

    _cycleRunning = false;
    if (mounted && _sessionManager.state == SessionState.paused) {
      _listenWhilePaused();
    }
  }

  // — Correção por voz —

  void _startCorrection(AiTurn turn) {
    _tracker.addCorrection(turn.correction?.correctForm ?? ''); // para o resumo
    _clearHelpCard();
    _correctionReaction = turn.correctionReaction!;
    final correctForm = turn.correction?.correctForm.trim() ?? '';
    _currentCorrectForm = correctForm;
    if (_nativeInstructions && correctForm.isNotEmpty) {
      // A1-B2: três blocos, sem misturar idiomas na mesma frase: o que errou
      // (em português), o que o aluno disse e a forma certa.
      // Só a parte da fala que foi corrigida (a fala pode ter outras frases).
      final said = focusOnCorrected(
          turn.correction!.originalUtterance, correctForm);
      final own = cleanExplanation(turn.instructionPt!,
          said: said, correct: correctForm);
      _instructionStatus =
          own == null ? 'explicação padrão (a da IA veio misturada)' : null;
      _correctionBlocks = (
        explanation: own ?? genericExplanation(turn.correction!.type),
        said: said,
        correct: correctForm,
      );
      _instructionPt = composeCorrection(
        explanation: _correctionBlocks!.explanation,
        said: said,
        correct: correctForm,
      );
    } else {
      _correctionBlocks = null;
      // Instrução reescrita em português, se a original veio em inglês.
      _instructionPt = _rewrittenInstruction ?? turn.instructionPt!;
    }
    _rewrittenInstruction = null;
    _inCorrection = true;
    _correctionStage = _CorrectionStage.reaction;
    _correctionSilences = 0;
  }

  // Reação → instrução → pergunta → escuta. "Repetir" repete a instrução;
  // qualquer outra fala é a nova tentativa. Pode ser retomada depois de uma
  // pausa, a partir da etapa em que parou.
  Future<void> _runCorrection() async {
    // A1-B2: sem a reação no idioma da aula, para a correção ficar toda em
    // blocos (português, a frase dita e a frase certa).
    if (_correctionStage == _CorrectionStage.reaction && _nativeInstructions) {
      _correctionStage = _CorrectionStage.instruction;
    }
    if (_correctionStage == _CorrectionStage.reaction) {
      _lastAiText = _correctionReaction;
      _lastAiTargetText = _correctionReaction;
      _addMessage(ChatMessage(ChatKind.ai, _correctionReaction));
      _sessionManager.transition(SessionState.aiSpeaking);
      await _tts.speak(_correctionReaction, rate: _rate, localeId: _localeId);
      if (_shouldStop()) return;
      _correctionStage = _CorrectionStage.instruction;
    }

    if (_correctionStage == _CorrectionStage.instruction) {
      final blocks = _correctionBlocks;
      _addMessage(blocks == null
          ? ChatMessage(ChatKind.correction, _instructionPt,
              hint: 'Diga a frase de novo, ou "repetir" para ouvir de novo.')
          : ChatMessage(ChatKind.correction, blocks.explanation,
              said: blocks.said,
              correct: blocks.correct,
              hint: 'Diga a frase de novo, ou "repetir" para ouvir de novo.'));
      _sessionManager.transition(SessionState.correcting);
      await _speakInstruction();
      if (_shouldStop()) return;
      _correctionStage = _CorrectionStage.prompt;
    }

    if (_correctionStage == _CorrectionStage.prompt) {
      _sessionManager.transition(SessionState.correcting);
      await _speakCorrectionPrompt();
      if (_shouldStop()) return;
      _correctionStage = _CorrectionStage.listening;
    }

    _sessionManager.transition(SessionState.listening);
    await _cues.play(Cue.listen);
    if (_shouldStop()) return;
    final result = await _stt.recognize(localeId: _localeId);
    if (_shouldStop()) return;
    unawaited(_cues.play(Cue.heard));
    _rememberHeard(result);
    if (await _handleControlCommand(result)) return;

    if (detectCommand(result.transcript,
            allowed: const {VoiceCommand.repeatInstruction}) !=
        null) {
      _showHeardCommand(VoiceCommand.repeatInstruction);
      _correctionStage = _CorrectionStage.instruction;
      return;
    }

    // Primeiro silêncio: repete a pergunta. No segundo, segue a conversa.
    if (result.transcript.isEmpty && _correctionSilences == 0) {
      _correctionSilences++;
      _correctionStage = _CorrectionStage.prompt;
      return;
    }

    // Nova tentativa (ou pedido de ajuda, ou o segundo silêncio).
    // Um pedido de ajuda no lugar da nova tentativa é reconhecido pela IA:
    // ela explica e a conversa segue a partir da pergunta repetida.
    _sessionManager.transition(SessionState.processing);
    final utterance = removeHesitations(result.transcript);
    final turn = await _conversation.sendTurn(
      userUtterance: utterance.text,
      profile: _profile ?? _defaultProfile,
      config: _config ?? _defaultConfig,
      isRetryAfterCorrection: true,
    );
    if (_shouldStop()) {
      _correctionStage = _CorrectionStage.instruction; // ao retomar
      return;
    }
    if (await _handleAiCommand(turn)) return;
    _markUtterance(turn,
        hesitation: utterance.found,
        retryTarget: _currentCorrectForm,
        said: utterance.text);
    _countTurnForMemory(result);
    _inCorrection = false;
    if (turn.hasCorrection) {
      // Errou de novo: nova correção, com a nova instrução.
      await _ensureNativeInstruction(turn);
      _startCorrection(turn);
      return;
    }
    _setNextTurn(turn);
  }

  // Avalia a última frase do aluno com um ícone: erro (a correção vem em
  // seguida), atenção (toque para ver o que melhorar) ou correta. Pedidos de
  // ajuda e comandos ficam sem ícone. Na nova tentativa depois de uma
  // correção ([retryTarget]), só é correta se ficou igual à forma certa.
  void _markUtterance(AiTurn turn,
      {required bool hesitation, String? retryTarget, String? said}) {
    if (turn.isHelp) return;
    if (turn.hasCorrection) return _markLastUser(SpeechMark.error);
    final target = retryTarget?.trim() ?? '';
    if (target.isNotEmpty && said != null) {
      final tried = focusOnCorrected(said, target);
      if (changedWords(tried, target).isNotEmpty ||
          changedWords(target, tried).isNotEmpty) {
        return _markLastUser(SpeechMark.attention,
            note: 'Ainda não ficou igual à forma certa:\n$target');
      }
    }
    if (hesitation) {
      return _markLastUser(SpeechMark.attention, note: hesitationTip);
    }
    _markLastUser(SpeechMark.correct);
  }

  void _markLastUser(SpeechMark mark, {String? note}) {
    final i = _lastUserIndex;
    if (!mounted || i == null || i >= _messages.length) return;
    if (_messages[i].kind != ChatKind.user) return; // virou comando
    setState(() => _messages[i] = _messages[i].withMark(mark, note: note));
  }

  // Pergunta depois da instrução, no idioma da instrução.
  Future<void> _speakCorrectionPrompt() {
    final native = _instructionLocaleId == nativeLanguage.localeId;
    final language = (_profile ?? _defaultProfile).targetLanguage;
    return _tts.speak(
      correctionPrompt(native ? null : language),
      rate: _rate,
      localeId: _instructionLocaleId,
    );
  }

  // — Comandos de controle e pausa por voz —

  // "Pausa" e "encerrar": tratados pelo app, na hora. Devolve true se a fala
  // era um desses comandos.
  Future<bool> _handleControlCommand(SttResult result) async {
    // Sem fala por causa do limite gratuito do Groq: avisa em voz alta e
    // pausa, em vez de ficar mudo repetindo a pergunta.
    if (result.transcript.isEmpty &&
        GroqLimit.instance.active &&
        isGroqLimitError(_stt.lastError)) {
      _addMessage(ChatMessage(ChatKind.system, GroqLimit.instance.message));
      await _tts.speak(GroqLimit.instance.message,
          rate: _rate, localeId: nativeLanguage.localeId);
      if (!mounted) return true;
      _sessionManager.transition(SessionState.paused);
      return true;
    }
    final command = detectCommand(result.transcript,
        allowed: const {VoiceCommand.pause, VoiceCommand.end});
    if (command != null) _showHeardCommand(command);
    switch (command) {
      case VoiceCommand.pause:
        _sessionManager.transition(SessionState.paused);
        return true;
      case VoiceCommand.end:
        await _endSession();
        return true;
      default:
        return false;
    }
  }

  // A IA reconheceu um pedido para encerrar ou pausar que escapou da lista
  // de comandos (outra frase ou outra tradução). Devolve true se agiu.
  Future<bool> _handleAiCommand(AiTurn turn) async {
    switch (turn.command) {
      case LessonCommand.end:
        _showHeardCommand(VoiceCommand.end);
        await _endSession();
        return true;
      case LessonCommand.pause:
        _showHeardCommand(VoiceCommand.pause);
        _sessionManager.transition(SessionState.paused);
        return true;
      case null:
        return false;
    }
  }

  // Nível Iniciante a Intermediário avançado: se a instrução de correção veio
  // em inglês fora das chaves, pede à IA que a reescreva em português.
  Future<void> _ensureNativeInstruction(AiTurn turn) async {
    final instruction = turn.instructionPt;
    // Com a forma certa, a correção é montada em blocos e uma explicação
    // misturada vira a padrão (sem pedir reescrita: poupa um pedido à IA).
    if (_nativeInstructions &&
        (turn.correction?.correctForm.trim() ?? '').isNotEmpty) {
      return;
    }
    if (instruction == null ||
        _instructionLocaleId != nativeLanguage.localeId ||
        !looksEnglishOutsideBraces(instruction)) {
      return;
    }
    final rewritten = await _conversation.rewriteInstruction(instruction);
    if (rewritten != null && !looksEnglishOutsideBraces(rewritten)) {
      _rewrittenInstruction = rewritten;
      _instructionStatus = 'reescrita em português';
      return;
    }
    // Rede de segurança: a reescrita falhou ou ainda veio misturada. Fala
    // uma instrução simples em português com a forma correta.
    final correctForm = turn.correction?.correctForm.trim() ?? '';
    _currentCorrectForm = correctForm;
    if (correctForm.isNotEmpty) {
      _rewrittenInstruction = fallbackInstruction(correctForm);
      _instructionStatus = 'trocada pela instrução padrão';
    } else {
      _instructionStatus = 'veio em inglês e não foi reescrita';
    }
  }

  // Encerra a aula (por voz ou pelo botão): mostra e fala o resumo, despede-se
  // no idioma da aula e volta para a tela principal.
  // Guarda a aula no histórico de progresso (uma vez; aulas sem fala não
  // contam). Chamado ao encerrar e também ao sair sem encerrar.
  void _recordProgress() {
    if (_progressRecorded) return;
    _progressRecorded = true;
    final now = DateTime.now();
    final summary = _tracker.summary(now);
    if (summary.isEmpty) return;
    // Frases para o aquecimento da próxima aula. Uma aula com poucas falas e
    // sem correções não apaga as da aula anterior (quase não houve conversa).
    if (summary.corrections.isNotEmpty) {
      unawaited(
        studentMemory.saveReviewItems(_language, summary.corrections, date: now),
      );
    } else if (summary.answers >= 3) {
      unawaited(studentMemory.saveReviewItems(_language, const []));
    }
    unawaited(
      progressStore.record(
        LessonRecord(
          date: now,
          seconds: summary.duration.inSeconds,
          answers: summary.answers,
          corrections: _tracker.correctionCount,
          words: _tracker.wordCount,
          language: _language,
        ),
      ),
    );
  }

  Future<void> _endSession() async {
    if (_ending) return;
    _ending = true;
    _clearHelpCard();
    _inCorrection = false;
    _recordProgress();
    final summary = _tracker.summary(DateTime.now());
    if (!summary.isEmpty) {
      _addMessage(ChatMessage(ChatKind.summary, '', summary: summary));
    }
    // Para a voz e o microfone na hora e guarda a memória (ver _onStateChanged).
    _sessionManager.transition(SessionState.ended);

    // Resumo falado no idioma nativo (Iniciante a Intermediário avançado). Em
    // Avançado e Fluente, que são só no idioma da aula, fica só na tela.
    if (!summary.isEmpty && _instructionLocaleId == nativeLanguage.localeId) {
      await _speakMixed(summary.spokenText());
    }
    if (!mounted) return;
    _addMessage(ChatMessage(ChatKind.ai, goodbyePhrase(_language)));
    await _tts.speak(goodbyePhrase(_language), rate: _rate, localeId: _localeId);
    if (!mounted) return;
    await Future.delayed(_returnHomeDelay);
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  static const _returnHomeDelay = Duration(seconds: 2);

  // — Modo intervalado —

  // Espera o intervalo antes da próxima pergunta. O microfone fica ligado
  // esperando "continuar" (segue antes do fim), "pausa" ou "encerrar"; outras
  // falas são ignoradas, e só há envio ao Whisper quando ele detecta fala.
  Future<void> _runInterval(Duration duration) async {
    final done = Completer<void>();
    _intervalDone = done;
    var left = duration.inSeconds;
    _intervalRemaining.value = left;
    _sessionManager.transition(SessionState.interval);

    final ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      left--;
      _intervalRemaining.value = left < 0 ? 0 : left;
      if (left <= 0) _finishInterval();
    });
    try {
      while (!done.isCompleted && !_shouldStop()) {
        final started = DateTime.now();
        final result = await _stt.recognize(localeId: _localeId);
        if (done.isCompleted || _shouldStop()) break;
        final command = detectCommand(result.transcript, allowed: const {
          VoiceCommand.resume,
          VoiceCommand.pause,
          VoiceCommand.end,
        });
        if (command != null) {
          _rememberHeard(result);
          _showHeardCommand(command);
        }
        switch (command) {
          case VoiceCommand.resume:
            _finishInterval();
          case VoiceCommand.pause:
            _sessionManager.transition(SessionState.paused);
          case VoiceCommand.end:
            await _endSession();
          default:
            // Se a escuta falhar na hora (ex.: microfone indisponível),
            // espera um pouco em vez de repetir sem parar.
            if (DateTime.now().difference(started) <
                const Duration(seconds: 1)) {
              await Future.delayed(const Duration(seconds: 1));
            }
        }
      }
    } finally {
      ticker.cancel();
      _intervalDone = null;
    }
  }

  // Encerra o intervalo: fim do tempo, "continuar" ou botão.
  void _finishInterval() {
    final done = _intervalDone;
    if (done == null || done.isCompleted) return;
    done.complete();
    _stt.cancel(); // interrompe a escuta do intervalo
  }

  // Durante a pausa, o microfone fica ligado esperando "continuar" ou
  // "encerrar". Só envia áudio ao Whisper quando detecta fala; outras falas
  // são ignoradas.
  Future<void> _listenWhilePaused() async {
    if (_pauseListening) return;
    _pauseListening = true;
    try {
      _addMessage(const ChatMessage(ChatKind.system, 'Aula pausada'));
      await _tts.speak(pausedPrompt,
          rate: _rate, localeId: nativeLanguage.localeId);
      while (mounted && _sessionManager.state == SessionState.paused) {
        final result = await _stt.recognize(localeId: _localeId);
        if (!mounted || _sessionManager.state != SessionState.paused) return;
        final command = detectCommand(result.transcript,
            allowed: const {VoiceCommand.resume, VoiceCommand.end});
        if (command != null) {
          _rememberHeard(result);
          _showHeardCommand(command);
        }
        switch (command) {
          case VoiceCommand.resume:
            _resumeSession();
            return;
          case VoiceCommand.end:
            await _endSession();
            return;
          default:
            break; // ignora outras falas
        }
      }
    } finally {
      _pauseListening = false;
    }
  }

  // Prepara a próxima fala da IA (retorno ou ajuda) e a pergunta seguinte.
  void _setNextTurn(AiTurn turn) {
    _lastAiText = turn.text;
    _lastAiIsHelp = turn.isHelp;
    _pendingFollowUp = turn.followUp;
    // Intervalo só depois de um comentário sobre a resposta (não na ajuda).
    _followUpSpaced = !turn.isHelp;
    _followUpSlower = turn.slower;
    _instructionPt = '';

    // Cartão de ajuda: a frase sobre a qual o aluno pediu ajuda (a última
    // fala da IA no idioma da aula) e a explicação. Fica visível até a
    // próxima resposta do aluno que não seja outro pedido de ajuda.
    if (turn.isHelp) {
      _helpSentence = _lastAiTargetText;
      _tracker.addWords(targetWords(turn.text)); // para o resumo da aula
    } else {
      _clearHelpCard();
    }
  }

  void _clearHelpCard() {
    _helpSentence = null;
  }

  SpeechRate get _rate => _config?.speechRate ?? SpeechRate.normal;

  // Uma velocidade abaixo da escolhida (para "mais devagar").
  SpeechRate get _slowerRate => switch (_rate) {
        SpeechRate.normal => SpeechRate.slow,
        _ => SpeechRate.verySlow,
      };

  // Fala a instrução de correção.
  Future<void> _speakInstruction() => _speakMixed(_instructionPt);

  // Fala um texto no idioma das instruções (nativo em A1-B2), com os
  // exemplos no idioma da aula entre aspas: cada trecho usa a voz do seu idioma.
  Future<void> _speakMixed(String text) async {
    final rate = _rate;
    if (_instructionLocaleId == _localeId) {
      await _tts.speak(text, rate: rate, localeId: _localeId);
      return;
    }
    for (final segment in splitTargetLanguage(text)) {
      // No encerramento (resumo), a aula já está "encerrada", mas a fala segue.
      if (!mounted || (_shouldStop() && !_ending)) return;
      await _tts.speak(
        segment.text,
        rate: rate,
        localeId: segment.target ? _localeId : _instructionLocaleId,
      );
    }
  }

  bool _shouldStop() =>
      !mounted ||
      _sessionManager.state == SessionState.paused ||
      _sessionManager.state == SessionState.ended;

  // Guarda a última fala reconhecida (exibida na tela) e o motivo técnico
  // de falha do reconhecimento (exibido só no debug).
  void _rememberHeard(SttResult result) {
    _lastHeard = result;
    _heardCommand = null;
    _lastSttError = _stt.lastError;
    _lastSttDebug = _stt.debugInfo;
    final transcript = result.transcript.trim();
    // Silêncio: nada do lado do aluno (ele não disse nada). A reação da IA
    // (a pergunta repetida) aparece do lado dela.
    // Balão novo mesmo se o aluno repetir a mesma frase.
    _lastUserIndex = null;
    if (mounted && transcript.isNotEmpty) {
      setState(() => _messages.add(ChatMessage(ChatKind.user, transcript)));
      _lastUserIndex = _messages.length - 1;
    }
  }

  // A fala foi um comando: o balão "Você" mostra o comando em português, e
  // não a tradução para o idioma da aula (ex.: "Encerrar a aula").
  void _showHeardCommand(VoiceCommand command) {
    _heardCommand = commandLabel(command);
    _replaceLastUserMessage(ChatMessage(ChatKind.command, _heardCommand!));
  }

  // Debug: confiança (ou motivo da falha) do reconhecimento e IA em uso.
  String get _debugLine {
    final service = _conversation;
    var ai = 'IA: mock';
    if (service is LlmDebugInfo) {
      final info = service as LlmDebugInfo;
      final model = info.lastModel?.split('/').last;
      final duration = info.lastDuration;
      final details = [
        ?model,
        if (duration != null)
          '${(duration.inMilliseconds / 1000).toStringAsFixed(1).replaceAll('.', ',')} s',
      ].join(', ');
      final error = info.lastError;
      ai = 'IA: ${info.providerName}'
          '${details.isNotEmpty ? ' ($details)' : ''}'
          '${error != null ? ' erro: $error' : ''}';
    }
    final heard = _lastHeard;
    if (heard == null) return ai;
    final stt = heard.transcript.isEmpty
        ? 'Fala (${_stt.engineName}): não reconhecida '
            '(${_lastSttError ?? 'sem fala detectada'})'
        : 'Fala (${_stt.engineName}): confiança '
            '${(heard.confidence * 100).round()}%'
            '${heard.language != null ? ' · idioma: ${heard.language}' : ''}';
    final levels = _lastSttDebug;
    final voice = _tts.debugInfo;
    return [
      stt,
      if (levels != null) 'Volume: $levels',
      if (voice != null) 'Voz: $voice',
      if (_openingStatus != null) 'Abertura: $_openingStatus',
      if (_instructionStatus != null) 'Instrução: $_instructionStatus',
      if (_memoryStatus != null) 'Memória: $_memoryStatus',
      ai,
    ].join('\n');
  }

  // Ao retomar no meio da correção, a instrução é repetida para dar contexto.
  void _resumeSession() {
    if (_inCorrection && _correctionStage == _CorrectionStage.listening) {
      _correctionStage = _CorrectionStage.instruction;
    }
    _sessionManager.transition(SessionState.ready);
  }

  StudentProfile get _defaultProfile => StudentProfile(
        targetLanguage: 'Inglês',
        cefrLevel: CefrLevel.a2,
        lastSessionConfig: SessionConfig(
          mode: SessionMode.continuous,
          speechRate: SpeechRate.normal,
        ),
      );

  SessionConfig get _defaultConfig => SessionConfig(
        mode: SessionMode.continuous,
        speechRate: SpeechRate.normal,
      );

  @override
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_sessionManager, showDebugInfo, appSettings]),
      builder: (context, _) {
        final state = _sessionManager.state;
        final paused = state == SessionState.paused;
        final isActive = state == SessionState.ready ||
            state == SessionState.aiSpeaking ||
            state == SessionState.listening ||
            state == SessionState.processing ||
            state == SessionState.correcting ||
            state == SessionState.interval;
        final profile = _profile;

        return ValueListenableBuilder<int>(
          valueListenable: _intervalRemaining,
          builder: (context, left, _) {
            final total = _config?.spacedInterval.inSeconds ?? 0;
            final inInterval = state == SessionState.interval && total > 0;
            return ChatLayout(
              title: profile?.targetLanguage ?? 'Aula',
              subtitle: profile == null
                  ? null
                  : '${profile.cefrLevel.label} · ${_config?.topic ?? 'Tema livre'}',
              messages: _messages,
              controller: _chatScroll,
              color: stateColor(state, correcting: _inCorrection),
              motion: orbMotion(state),
              level: voiceLevel,
              hideAiText: appSettings.value.hideAiText,
              translatable: paused,
              onTranslate: (text) => _conversation.translate(text,
                  profile: _profile ?? _defaultProfile),
              headerActions: [
                // Esconder ou mostrar o texto da IA durante a aula.
                IconButton(
                  tooltip: appSettings.value.hideAiText
                      ? 'Mostrar o texto da IA'
                      : 'Esconder o texto da IA',
                  icon: Icon(
                    appSettings.value.hideAiText
                        ? Icons.hearing_rounded
                        : Icons.subtitles_rounded,
                    color: appSettings.value.hideAiText
                        ? ChatColors.listening
                        : ChatColors.muted,
                  ),
                  onPressed: () => appSettings.update(
                    (c) => c.copyWith(hideAiText: !c.hideAiText),
                  ),
                ),
              ],
              activity: _activity(state),
              progress: inInterval ? left / total : null,
              onOrbTap: state == SessionState.interval ? _finishInterval : null,
              note: _statusNote(state),
              placeholder: state == SessionState.noPermission
                  ? _NoPermissionView(isPermanent: false, onRetry: _prepare)
                  : null,
              debugPanel: showDebugInfo.value ? _buildDebugPanel() : null,
              leftButton: CornerButton(
                icon: paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                label: paused ? 'Continuar' : 'Pausar',
                onTap: isActive
                    ? () => _sessionManager.transition(SessionState.paused)
                    : paused
                        ? _resumeSession
                        : null,
              ),
              rightButton: CornerButton(
                icon: Icons.close_rounded,
                label: 'Encerrar',
                color: ChatColors.error,
                // Mesmo caminho do comando de voz: resumo, despedida e Home.
                onTap: isActive || paused ? _endSession : null,
              ),
            );
          },
        );
      },
    );
  }

  // Três pontos no balão: a IA pensando, ou o aluno falando (escuta da
  // resposta; não no intervalo nem na pausa, que só esperam comandos).
  ChatActivity _activity(SessionState state) => switch (state) {
        SessionState.processing ||
        SessionState.preparing =>
          ChatActivity.aiThinking,
        SessionState.listening => ChatActivity.userSpeaking,
        _ => ChatActivity.none,
      };

  // Aviso curto acima da barra, só quando não dá para entender só pela cor.
  // O aviso de limite só aparece quando a fala vai à nuvem: no aparelho, o
  // limite do Whisper não afeta a aula.
  String? _statusNote(SessionState state) => GroqLimit.instance.active &&
          _stt.engineName != 'No aparelho'
      ? GroqLimit.instance.notice.value
      : switch (state) {
        SessionState.interval =>
          'Diga "continuar" ou toque no círculo para seguir agora.',
        SessionState.paused =>
          'Pausada · toque numa fala da IA para ver a tradução',
        SessionState.noConnectivity => 'Sem conexão. Verifique sua rede.',
        SessionState.reconnecting => 'Reconectando...',
        SessionState.processingTimeout ||
        SessionState.ttsUnavailable ||
        SessionState.serviceUnavailable ||
        SessionState.interrupted ||
        SessionState.lowConfidenceRetry =>
          'Algo deu errado. Tente novamente.',
        _ => null,
      };

  // Debug: linha pequena no topo, com o botão de forçar estado.
  Widget _buildDebugPanel() {
    return Container(
      width: double.infinity,
      color: Colors.black54,
      constraints: const BoxConstraints(maxHeight: 150),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_debugLine,
                style: const TextStyle(fontSize: 11, color: ChatColors.muted)),
            const SizedBox(height: 4),
            _buildDebugBar(),
          ],
        ),
      ),
    );
  }

  Widget _buildDebugBar() {
    const states = [
      SessionState.preparing,
      SessionState.ready,
      SessionState.aiSpeaking,
      SessionState.listening,
      SessionState.processing,
      SessionState.correcting,
      SessionState.interval,
      SessionState.paused,
      SessionState.ended,
      SessionState.noPermission,
      SessionState.noConnectivity,
      SessionState.reconnecting,
    ];

    return Container(
      color: Colors.black87,
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(left: 12, bottom: 4),
            child: Text('DEBUG — forçar estado',
                style: TextStyle(color: Colors.yellow, fontSize: 11)),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: states.map((s) {
                final isActive = _sessionManager.state == s;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: GestureDetector(
                    onTap: () => _sessionManager.transition(s),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: isActive ? Colors.yellow : Colors.white24,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        s.name,
                        style: TextStyle(
                          fontSize: 11,
                          color: isActive ? Colors.black : Colors.white,
                          fontWeight: isActive
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  void _onLimitChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    GroqLimit.instance.notice.removeListener(_onLimitChanged);
    _stt.cancel(); // desliga o microfone ao sair da tela
    _tts.stop(); // interrompe a voz ao sair da tela
    unawaited(_cues.dispose());
    voiceLevel.value = 0; // o círculo volta ao repouso
    unawaited(WakelockPlus.disable().catchError((_) {})); // a tela volta a apagar
    // Saiu sem encerrar (ex.: botão voltar): guarda o que falta na memória.
    // Usa só o serviço e o armazenamento, não a tela.
    unawaited(_refreshMemory());
    _recordProgress(); // saiu sem encerrar: a aula conta do mesmo jeito
    appSettings.removeListener(_applyListeningFocus);
    unawaited(_keepAlive.stop()); // tira a notificação da aula
    _sessionManager.removeListener(_onStateChanged);
    _sessionManager.dispose();
    _intervalRemaining.dispose();
    super.dispose();
  }
}

// — Views —

class _NoPermissionView extends StatelessWidget {
  final bool isPermanent;
  final VoidCallback onRetry;

  const _NoPermissionView({required this.isPermanent, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.mic_off, size: 72, color: Colors.red),
          const SizedBox(height: 24),
          const Text(
            'O microfone é necessário para a sessão de conversação.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            icon: Icon(isPermanent ? Icons.settings : Icons.mic),
            label: Text(
                isPermanent ? 'Abrir configurações' : 'Permitir microfone'),
            onPressed: isPermanent ? openAppSettings : onRetry,
          ),
        ],
      ),
    );
  }
}


/// Etapas da correção por voz.
enum _CorrectionStage { reaction, instruction, prompt, listening }
