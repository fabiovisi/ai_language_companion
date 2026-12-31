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
import '../../core/services/whisper_stt_service.dart';
import '../../core/storage/drill_progress_store.dart';
import '../../core/storage/memory_store.dart';
import '../../core/storage/progress_store.dart';
import '../../core/storage/settings_controller.dart';
import '../../domain/drill/drill_progress.dart';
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

/// Pedidos dos botões grandes.
enum _DrillAction { repeat, skip }

class _DrillResult {
  final DrillPhrase phrase;
  final int percent; // a melhor nota entre as tentativas
  const _DrillResult(this.phrase, this.percent);
}

class _DrillScreenState extends State<DrillScreen> {
  // Itens pedidos à IA de cada vez (um pedido serve para vários itens: poupa
  // o limite diário do Groq).
  static const _batchSize = 8;
  // Abaixo disto, a frase vai para a revisão da próxima aula.
  static const _weakBelow = 70;

  // Onde o aluno está no exercício (fase e acertos), guardado por idioma.
  DrillProgress? _progress;
  // Itens praticados por último, para a IA não repetir.
  List<String> _recent = [];
  // Passou de fase no último item: o próximo lote é da fase nova.
  bool _stageChanged = false;
  // Botão tocado ("Repetir" ou "Pular"), ainda não atendido.
  _DrillAction? _action;
  // A IA está dizendo o item (ainda escondido): mostra os três pontos dela.
  bool _speakingItem = false;
  // A frase dita depois do som de erro, sorteada.
  final _missLines = LinePicker(missLines);
  // Aviso de carregamento no centro da tela, até a voz da instrução tocar
  // (antes a tela ficava parada uns segundos, sem dizer nada).
  String? _loading = 'Preparando o exercício...';

  final _sessionManager = SessionStateManager();
  late final _keepAlive = LessonKeepAlive(onCommand: _onNotificationCommand);
  final _permissionHandler = AppPermissionHandler();
  final SttService _stt = createSttService(repetition: true);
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
  // A nota de cada tentativa avaliada (inclusive as erradas), para a média
  // do fim: com só a melhor nota de cada item, errar e acertar na segunda
  // vez dava 100%.
  final _attemptScores = <int>[];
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
    voiceLevel.addListener(_onVoiceLevel);
    _prepare();
  }

  // A voz começou a tocar (o volume dela mexe): some o "Carregando a voz".
  void _onVoiceLevel() {
    if (_loading != null && voiceLevel.value > 0.02 && mounted) {
      setState(() => _loading = null);
    }
  }

  @override
  void dispose() {
    _stt.cancel();
    _tts.stop();
    unawaited(_cues.dispose());
    voiceLevel.removeListener(_onVoiceLevel);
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
      // O serviço da notificação sobe em paralelo: esperar por ele atrasava
      // o começo.
      unawaited(_keepAlive.start());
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
    // O modelo de reconhecimento (~650 MB) e a voz do idioma da aula
    // carregam uns 2 s depois, com a instrução já tocando: carregar tudo
    // junto disputava o processador com a geração da fala da instrução, que
    // demorava a começar.
    unawaited(Future.delayed(const Duration(seconds: 2), () {
      if (!mounted || _ending) return;
      final stt = _stt;
      if (stt is LocalSttService) {
        unawaited(stt.warmUp(localeId: _localeId));
      }
      unawaited(_tts.warmUp([_localeId]));
    }));
    // Onde o aluno parou neste idioma (na primeira vez, a fase do nível).
    final progress = await drillProgressStore.load(
        _language, _studentProfile.cefrLevel);
    _recent = await drillProgressStore.loadRecent(_language);
    if (!mounted || _ending) return;
    setState(() => _progress = progress);
    // Pede o primeiro lote e já fala a instrução, ao mesmo tempo (antes, a
    // instrução só começava depois de a IA criar os itens).
    final firstBatch = _fetchBatch(progress.stage);
    _clock.start();
    final stage = progress.stage;
    // Deixa claro que é para repetir no idioma da aula, e não traduzir (o
    // aluno chegou a dizer a tradução em português).
    // Curta, e a primeira frase bem curta: a voz fala frase a frase e começa
    // assim que a primeira fica pronta.
    if (mounted) setState(() => _loading = 'Carregando a voz...');
    final intro = _say('Fase ${stage.number}: ${stage.spoken}. Repita em '
        '${_language.toLowerCase()} o que ouvir. Acerte '
        '${DrillProgress.passHits} de ${DrillProgress.roundSize} para passar.');
    await intro;
    // Voz do sistema (sem o volume da voz neural): some ao fim da instrução.
    if (mounted && _loading != null) setState(() => _loading = null);
    if (!mounted || _ending) return;
    _sessionManager.transition(SessionState.preparing);
    var batch = await firstBatch;
    if (!mounted || _ending) return;

    // Sem limite de itens: segue até o aluno encerrar. O próximo lote é pedido
    // 3 itens antes de o atual acabar, para não haver espera no meio.
    Future<List<DrillPhrase>>? nextBatch;
    var i = 0;
    while (mounted && !_ending) {
      if (i >= batch.length) {
        _sessionManager.transition(SessionState.preparing);
        final current = {for (final p in batch) p.text.toLowerCase()};
        final fresh =
            await (nextBatch ?? _fetchBatch(_progress!.stage));
        nextBatch = null;
        // Sem repetir o que acabou de sair.
        batch = [
          for (final p in fresh)
            if (!current.contains(p.text.toLowerCase())) p,
        ];
        if (batch.isEmpty) batch = fresh; // só repetidos: melhor que parar
        i = 0;
        if (!mounted || _ending || batch.isEmpty) break;
      }
      if (nextBatch == null && batch.length - i <= 3) {
        nextBatch = _fetchBatch(_progress!.stage,
            alsoAvoid: [for (final p in batch.skip(i)) p.text]);
      }
      final outcome = await _practice(batch[i]);
      if (!mounted || _ending) break;
      if (outcome == _Outcome.interrupted) {
        await _awaitResume(); // pausa: ao voltar, repete o mesmo item
        continue;
      }
      i++;
      if (_stageChanged) {
        _stageChanged = false;
        batch = const []; // fase nova: o próximo lote é dela
        nextBatch = null; // o antecipado era da fase anterior
      }
    }
    if (mounted && !_ending) await _finish();
  }

  // Um lote de itens da fase, sem os praticados por último (nem os
  // [alsoAvoid], ainda por praticar no lote atual). Não muda o estado da tela:
  // pode correr enquanto a IA fala.
  Future<List<DrillPhrase>> _fetchBatch(DrillStage stage,
      {List<String> alsoAvoid = const []}) async {
    final avoid = [
      ...(_recent.length > 40 ? _recent.sublist(_recent.length - 40) : _recent),
      ...alsoAvoid,
    ];
    final items = await _conversation.generatePhrases(
      profile: _studentProfile,
      config: _sessionConfig,
      count: _batchSize,
      stage: stage,
      avoid: avoid,
    );
    // Sem repetir dentro do lote.
    final seen = <String>{};
    return [
      for (final item in items)
        if (seen.add(item.text.toLowerCase())) item,
    ];
  }

  // Conta o item na rodada (acerto na primeira tentativa, ou erro) e, no
  // décimo, diz o resultado: passou de fase (7 de 10) ou mais uma rodada.
  Future<void> _countItem(bool hit) async {
    final current = _progress;
    if (current == null) return;
    final r = current.record(hit);
    setState(() => _progress = r.progress);
    unawaited(drillProgressStore.save(_language, r.progress));
    final end = r.end;
    if (end == null) return;
    const size = DrillProgress.roundSize;
    final stage = r.progress.stage;
    if (end.advanced) {
      _stageChanged = true;
      _addMessage(ChatMessage(ChatKind.system, '${end.hits} de $size'));
      await _cues.play(Cue.levelUp);
      await _say('Muito bem! Você acertou ${end.hits} de $size e passou para '
          'a fase ${stage.number}: ${stage.spoken}.');
      // Fase nova, tela nova: a conversa da fase anterior some.
      if (mounted) {
        setState(_messages.clear);
        _addMessage(ChatMessage(
            ChatKind.system, 'Fase ${stage.number} · ${stage.label}'));
      }
    } else if (end.passed) {
      // Última fase: não há para onde subir.
      _addMessage(ChatMessage(ChatKind.system, '${end.hits} de $size'));
      await _say('Muito bem! Você acertou ${end.hits} de $size. '
          'Vamos para mais uma rodada.');
    } else {
      _addMessage(ChatMessage(ChatKind.system,
          '${end.hits} de $size · precisa de ${DrillProgress.passHits}'));
      await _say('Você acertou ${end.hits} de $size. Para passar de fase, são '
          '${DrillProgress.passHits}. Vamos para mais uma rodada.');
    }
  }

  // — Botões "Ouvir de novo" e "Pular" —
  // Interrompem a voz ou o microfone na hora; a ação é atendida no ponto
  // seguro do ciclo (os comandos por voz em português falhavam com palavras
  // soltas: o reconhecimento não sabe se a fala era português ou inglês).

  void _onAction(_DrillAction action) {
    if (_ending || _stopped) return;
    _action = action;
    _tts.stop();
    _stt.cancel();
  }

  _DrillAction? _takeAction() {
    final action = _action;
    _action = null;
    return action;
  }

  // Com o debug ligado, mostra por que a fala não virou texto: o microfone
  // não captou fala, ou o modelo recebeu o áudio e não devolveu texto.
  // O motivo técnico (microfone sem fala ou modelo sem texto) não aparece na
  // tela do exercício: o dono achou que poluía, mesmo com o debug ligado. Fica
  // só no log de desenvolvimento.
  void _showWhyNotHeard() {
    if (!kDebugMode) return;
    final why = [?_stt.lastError, ?_stt.debugInfo].join(' · ');
    if (why.isNotEmpty) debugPrint('Repetir frases · ${_stt.engineName}: $why');
  }

  // Guarda o item entre os praticados por último.
  void _remember(DrillPhrase phrase) {
    _recent = [..._recent, phrase.text];
    if (_recent.length > DrillProgressStore.maxRecent) {
      _recent = _recent.sublist(_recent.length - DrillProgressStore.maxRecent);
    }
    unawaited(drillProgressStore.saveRecent(_language, _recent));
  }

  // Um item: fala, escuta, nota. Se a nota for baixa, tenta de novo (uma
  // vez), mais devagar.
  Future<_Outcome> _practice(DrillPhrase phrase) async {
    // Fases de palavras soltas: a escuta aceita falas bem curtas e termina
    // mais cedo (senão uma palavra curta virava "não ouvi").
    final short = (_progress?.stage.maxWords ?? 99) <= 3;
    final stt = _stt;
    if (stt is LocalSttService) {
      stt.shortAnswers = short;
    } else if (stt is WhisperSttService) {
      stt.shortAnswers = short;
    }
    // A frase fica escondida: o aluno precisa ouvir e repetir de memória. O
    // texto e a tradução aparecem depois da primeira tentativa (ou ao pular).
    var revealed = false;
    // Posição do balão escondido da IA ("•••• •••••") na conversa.
    int? slot;
    // Depois que a IA fala: o balão dela com as bolinhas (sem isso, entre os
    // três pontos e a tentativa a tela ficava vazia).
    void showHidden() {
      if (revealed || slot != null || !mounted) return;
      _addMessage(ChatMessage(ChatKind.ai, maskText(phrase.text), masked: true));
      slot = _messages.length - 1;
    }

    // Depois da tentativa (ou ao pular): troca as bolinhas pelo texto, com a
    // tradução no mesmo balão.
    void reveal() {
      if (revealed) return;
      revealed = true;
      final shown =
          ChatMessage(ChatKind.ai, phrase.text, translation: phrase.meaning);
      final i = slot;
      if (mounted && i != null && i < _messages.length && _messages[i].masked) {
        setState(() => _messages[i] = shown);
      } else {
        _addMessage(shown);
      }
    }

    var attempt = 0, silences = 0, best = -1;
    // O resultado da primeira tentativa: é ele que conta na rodada (a
    // segunda, mais devagar, é só treino).
    bool? firstHit;

    // Fecha o item na rodada: a primeira tentativa decide; sem tentativa
    // nenhuma, pular conta como erro.
    Future<void> count({required bool skipped}) async {
      if (firstHit != null) {
        await _countItem(firstHit);
      } else if (skipped) {
        await _countItem(false);
      }
    }

    Future<_Outcome> skip() async {
      reveal();
      _remember(phrase);
      await count(skipped: true);
      return _Outcome.done;
    }

    while (true) {
      if (_stopped) return _Outcome.interrupted;
      // Três pontos do lado da IA enquanto ela diz o item (escondido).
      _speakingItem = true;
      _sessionManager.transition(SessionState.aiSpeaking);
      await _tts.speak(phrase.text,
          rate: attempt == 0 ? _rate : _slowerRate, localeId: _localeId);
      _speakingItem = false;
      if (_stopped) return _Outcome.interrupted;
      showHidden();
      switch (_takeAction()) {
        case _DrillAction.skip:
          return await skip();
        case _DrillAction.repeat:
          continue; // ouve de novo, sem contar como tentativa
        case null:
          break;
      }

      _sessionManager.transition(SessionState.listening);
      await _cues.play(Cue.listen); // avisa: pode falar
      if (_stopped) return _Outcome.interrupted;
      final heard = await _stt.recognize(localeId: _localeId);
      if (_stopped) return _Outcome.interrupted;
      switch (_takeAction()) {
        case _DrillAction.skip:
          return await skip();
        case _DrillAction.repeat:
          continue;
        case null:
          break;
      }
      // Sem o som de "recebi": o de acerto ou de erro vem logo em seguida.
      var text = heard.transcript.trim();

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

      const allowed = {
        VoiceCommand.pause,
        VoiceCommand.end,
        VoiceCommand.repeatInstruction,
        VoiceCommand.next,
      };
      // Só o comando dito por inteiro (os botões são o caminho principal): a
      // comparação aproximada confundia palavras com comandos.
      final command = detectCommand(text, allowed: allowed);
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
          return await skip(); // pulou: conta como erro
        default:
          break;
      }

      if (text.isEmpty) {
        silences++;
        _showWhyNotHeard();
        if (silences >= 2) {
          // Desiste do item, mas avisa: antes seguia sem dizer nada, e a
          // palavra aparecia do lado da IA sem nota. Não ouvir é falha
          // técnica: sem tentativa, o item não conta na rodada.
          reveal();
          _remember(phrase);
          _addMessage(const ChatMessage(ChatKind.system,
              'Não consegui ouvir. Vamos para a próxima.'));
          await _say('Não consegui ouvir. Vamos para a próxima.');
          await count(skipped: false);
          return _Outcome.done;
        }
        await _say('Não ouvi. Vamos de novo.');
        continue;
      }

      _sessionManager.transition(SessionState.processing);
      final score = scoreRepetition(phrase.text, text);
      best = math.max(best, score.percent);
      firstHit ??= score.isHit;
      _attemptScores.add(score.percent);
      attempt++;
      // Acerto: nota boa e nenhuma palavra perdida.
      final good = score.isHit;
      final retry = !good && attempt < 2;

      // Ícone na frase do aluno, como na conversa: verde (acerto), âmbar
      // (quase: toque para ver as palavras) ou vermelho (vai de novo).
      final mark = score.isHit
          ? SpeechMark.correct
          : score.percent >= 45
              ? SpeechMark.attention
              : SpeechMark.error;
      // Primeiro o que a IA disse (à esquerda), depois a fala do aluno (à
      // direita): na ordem inversa, a frase certa logo abaixo parecia a fala
      // do aluno indo para o lado da IA.
      reveal();
      _addMessage(ChatMessage(
        ChatKind.user,
        text,
        mark: mark,
        // O ícone já diz se acertou; a nota e as palavras ficam na dica (toque
        // na frase), para não encher a conversa.
        markNote: mark != SpeechMark.attention
            ? null
            : score.toPractice.isEmpty
                ? 'Clareza ${score.percent}%. Repita com calma.'
                : 'Clareza ${score.percent}%. Para treinar: '
                    '${score.toPractice.join(', ')}',
      ));
      await _feedback(score, retry: retry);
      if (_stopped) return _Outcome.interrupted;

      if (good || !retry) {
        _results.add(_DrillResult(phrase, best));
        _remember(phrase);
        await count(skipped: false);
        return _Outcome.done;
      }
    }
  }

  // Depois de cada tentativa. Acerto: só o som de sucesso, e segue (o
  // "Excelente!" falado ficava repetitivo). Erro: o som de erro, "Temos um
  // problema aqui" e as palavras para treinar, ditas na voz do idioma da aula.
  Future<void> _feedback(RepetitionScore score, {required bool retry}) async {
    if (score.isHit) {
      await _cues.play(Cue.success);
      return;
    }
    await _cues.play(Cue.fail);
    if (_stopped) return;
    final miss = _missLines.next();
    await _say(retry
        ? '$miss Vamos de novo, mais devagar.'
        : '$miss Vamos para a próxima.');
    if (_stopped) return;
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
      const allowed = {VoiceCommand.resume, VoiceCommand.end};
      // Na pausa só valem "continuar" e "encerrar": pode comparar de forma
      // aproximada sempre.
      final command =
          detectCommandLoosely(result.transcript, allowed: allowed);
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

  int get _average => averageScore(_attemptScores);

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
        final p = _progress;
        final where =
            p == null ? '' : ' Você está na fase ${p.stage.number}.';
        await _tts.speak(
            'Fim do exercício. Sua clareza média foi $_average por cento.$where',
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
        // A IA dizendo o item: os três pontos dela, no lugar do texto, que
        // só aparece depois da tentativa.
        SessionState.aiSpeaking when _speakingItem => ChatActivity.aiThinking,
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
          topPanel: _progress == null ? null : DrillProgressPanel(_progress!),
          actionBar: DrillActionButtons(
            onRepeat: _ending || !active
                ? null
                : () => _onAction(_DrillAction.repeat),
            onSkip:
                _ending || !active ? null : () => _onAction(_DrillAction.skip),
          ),
          messages: _messages,
          controller: _chatScroll,
          color: stateColor(state),
          motion: orbMotion(state),
          level: voiceLevel,
          activity: _activity(state),
          note: (GroqLimit.instance.active && _stt.engineName != 'No aparelho'
              ? GroqLimit.instance.notice.value
              : paused
                  ? 'Pausado · diga "continuar" para voltar'
                  : null),
          placeholder: state == SessionState.noPermission
              ? _NoMicrophone(onRetry: _prepare)
              : _loading != null
                  ? DrillLoading(_loading!)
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

/// O que a IA diz depois do som de erro, sorteado: no começo se erra muito, e
/// a mesma frase toda vez ficava repetitiva. Curtas, em português.
const missLines = [
  'Temos um problema aqui.',
  'Não foi bem assim.',
  'Quase, mas não exatamente.',
  'Ainda não ficou igual.',
  'Saiu um pouco diferente.',
  'Essa ficou para a próxima.',
  'Faltou alguma coisa.',
];

/// Sorteia uma das [options] sem repetir a última.
class LinePicker {
  LinePicker(this.options, {math.Random? random})
      : _random = random ?? math.Random();
  final List<String> options;
  final math.Random _random;
  int? _last;

  String next() {
    if (options.length < 2) return options.first;
    var i = _random.nextInt(options.length - 1);
    if (_last != null && i >= _last!) i++; // pula a última
    _last = i;
    return options[i];
  }
}

/// Média das notas de todas as tentativas (0 se não houve nenhuma).
/// Ex.: [60, 100] → 80 (errou e depois acertou: não é 100).
int averageScore(List<int> scores) => scores.isEmpty
    ? 0
    : (scores.fold<int>(0, (sum, s) => sum + s) / scores.length).round();

/// Progresso no exercício: a fase, a barra de acertos para a próxima e os
/// acertos seguidos.
class DrillProgressPanel extends StatelessWidget {
  final DrillProgress progress;
  const DrillProgressPanel(this.progress, {super.key});

  // Enxuto (pedido do dono: muita informação junta confundia): a fase e os
  // acertos numa linha e, embaixo, a rodada em 10 partes: verde (acerto),
  // vermelho (erro), cinza (ainda não feito).
  @override
  Widget build(BuildContext context) {
    final stage = progress.stage;
    const size = DrillProgress.roundSize;
    const goal = DrillProgress.passHits;
    final round = progress.round;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Fase ${stage.number} · ${stage.label}',
                  style: AppText.subtitle.copyWith(fontSize: 15),
                ),
              ),
              Semantics(
                label: '${progress.hits} acertos; precisa de $goal de $size',
                child: Text('${progress.hits}/$goal',
                    style: AppText.caption
                        .copyWith(color: ChatColors.listening)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (var i = 0; i < size; i++)
                Expanded(
                  child: Container(
                    height: 6,
                    margin: EdgeInsets.only(right: i < size - 1 ? 3 : 0),
                    decoration: BoxDecoration(
                      color: i >= round.length
                          ? AppColors.surfaceHigh
                          : round[i]
                              ? ChatColors.listening
                              : ChatColors.error,
                      borderRadius: BorderRadius.circular(Radii.pill),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Botões grandes do exercício: ouvir o item de novo e pular.
class DrillActionButtons extends StatelessWidget {
  final VoidCallback? onRepeat;
  final VoidCallback? onSkip;
  const DrillActionButtons({super.key, this.onRepeat, this.onSkip});

  Widget _button(IconData icon, String label, VoidCallback? onTap) => Expanded(
        child: SizedBox(
          height: 56,
          child: OutlinedButton.icon(
            onPressed: onTap,
            icon: Icon(icon, size: 26),
            label: Text(label, style: AppText.subtitle.copyWith(fontSize: 16)),
            style: OutlinedButton.styleFrom(
              foregroundColor: ChatColors.text,
              backgroundColor: AppColors.surface,
              side: const BorderSide(color: AppColors.border),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Radii.m)),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        // "Repetir": ouvir o item de novo ("Ouvir de novo" quebrava em duas
        // linhas no celular).
        _button(Icons.replay_rounded, 'Repetir', onRepeat),
        const SizedBox(width: Space.m),
        _button(Icons.skip_next_rounded, 'Pular', onSkip),
      ],
    );
  }
}

/// Aviso de carregamento no centro da tela, no começo do exercício.
class DrillLoading extends StatelessWidget {
  final String text;
  const DrillLoading(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 36,
              height: 36,
              child: CircularProgressIndicator(
                  strokeWidth: 3, color: ChatColors.listening),
            ),
            const SizedBox(height: Space.l),
            Text(text,
                textAlign: TextAlign.center,
                style: AppText.subtitle.copyWith(fontSize: 16)),
            const SizedBox(height: Space.xs),
            const Text('Na primeira vez pode levar alguns segundos.',
                textAlign: TextAlign.center, style: AppText.caption),
          ],
        ),
      ),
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
