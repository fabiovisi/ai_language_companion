import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/drill/drill_progress.dart';
import '../../domain/models/session_config.dart';
import '../../domain/models/student_profile.dart';
import 'conversation_prompt.dart';
import 'conversation_service.dart';

/// Conversa com IA pelo Groq (nível gratuito, uso pessoal).
///
/// A chave vem do comando de execução:
///   flutter run ... --dart-define=GROQ_API_KEY=$env:GROQ_API_KEY
class GroqConversationService implements ConversationService, LlmDebugInfo {
  static const _apiKey = String.fromEnvironment('GROQ_API_KEY');
  static const _endpoint = 'https://api.groq.com/openai/v1/chat/completions';

  // Em ordem de preferência; se um falhar por sobrecarga ou limite, usa o próximo.
  static const _models = ['openai/gpt-oss-120b', 'openai/gpt-oss-20b'];
  static const _timeout = Duration(seconds: 10);

  /// True quando a chave foi informada no comando de execução.
  static bool get isConfigured => _apiKey.isNotEmpty;

  final http.Client _client = http.Client();
  final ConversationHistory _history = ConversationHistory();
  final LessonLog _lessonLog = LessonLog(); // perguntas já respondidas
  final TurnStyler _styler = TurnStyler(); // estilo de cada resposta

  @override
  String get providerName => 'Groq';
  @override
  String? lastModel;
  @override
  Duration? lastDuration;
  @override
  String? lastError;

  @override
  Future<AiTurn> startConversation({
    required StudentProfile profile,
    required SessionConfig config,
    String? previousLesson,
    List<String> reviewItems = const [],
  }) async {
    final turn = await _turn(
        openingMessage(config,
            previousLesson: previousLesson, reviewItems: reviewItems),
        '',
        profile,
        config);
    // Sem resposta válida da IA: abertura fixa no idioma da aula.
    return lastError != null || turn.hasCorrection
        ? fallbackOpening(profile.targetLanguage)
        : turn;
  }

  @override
  Future<AiTurn> sendTurn({
    required String userUtterance,
    required StudentProfile profile,
    required SessionConfig config,
    bool isRetryAfterCorrection = false,
  }) =>
      _turn(
          withStyle(
              markUtterance(userUtterance, isRetry: isRetryAfterCorrection),
              _styler.next(listeningFocus: comprehensionFocus)),
          userUtterance, profile, config);

  Future<AiTurn> _turn(String message, String userUtterance,
      StudentProfile profile, SessionConfig config) async {
    lastError = null;
    lastModel = null;
    final language = profile.targetLanguage;

    final messages = [
      {
        'role': 'system',
        'content': conversationInstructions(profile, config,
            memory: memory, lessonSoFar: _lessonLog.promptText),
      },
      for (final e in _history.exchanges) ...[
        {'role': 'user', 'content': e.user},
        {'role': 'assistant', 'content': e.model},
      ],
      {'role': 'user', 'content': message},
    ];

    final watch = Stopwatch()..start();
    try {
      for (final model in _models) {
        final rawJson = await _tryModel(model, messages);
        if (rawJson == null) continue; // falha temporária: tenta o próximo

        final AiTurn turn;
        final Map<String, dynamic> data;
        try {
          data = jsonDecode(rawJson) as Map<String, dynamic>;
          turn = turnFromJson(data, userUtterance, language);
        } catch (_) {
          lastError = 'resposta em formato inesperado ($model)';
          continue;
        }

        lastModel = model;
        lastError = null;
        _history.add(message, compactJson(rawJson));
        _lessonLog.record(userUtterance, data);
        return turn;
      }
    } catch (e) {
      lastError = e.toString();
    } finally {
      lastDuration = watch.elapsed;
    }

    lastError ??= 'nenhum modelo respondeu';
    return AiTurn(text: fallbackPhrase(language));
  }

  @override
  Future<String?> rewriteInstruction(String instruction) async {
    final messages = [
      {'role': 'system', 'content': instructionRewriteInstructions},
      {'role': 'user', 'content': instruction},
    ];
    try {
      for (final m in _models) {
        final raw = await _tryModel(m, messages);
        if (raw == null) continue;
        try {
          return rewrittenInstructionFromJson(
              jsonDecode(raw) as Map<String, dynamic>);
        } catch (_) {
          continue;
        }
      }
    } catch (_) {}
    return null;
  }

  @override
  Future<String?> translate(String text,
      {required StudentProfile profile}) async {
    final messages = [
      {'role': 'system', 'content': translationInstructions(profile.targetLanguage)},
      {'role': 'user', 'content': text},
    ];
    // Roda à parte: não altera o debug da conversa.
    final error = lastError, model = lastModel, duration = lastDuration;
    try {
      for (final m in _models) {
        final raw = await _tryModel(m, messages);
        if (raw == null) continue;
        try {
          final result =
              translationFromJson(jsonDecode(raw) as Map<String, dynamic>);
          if (result != null) return result;
        } catch (_) {
          continue;
        }
      }
    } catch (_) {
    } finally {
      lastError = error;
      lastModel = model;
      lastDuration = duration;
    }
    return null;
  }

  @override
  Future<List<DrillPhrase>> generatePhrases({
    required StudentProfile profile,
    required SessionConfig config,
    int count = 6,
    DrillStage? stage,
    List<String> avoid = const [],
  }) async {
    final messages = [
      {
        'role': 'system',
        'content': phraseDrillInstructions(profile, config, count,
            stage: stage, avoid: avoid),
      },
      {'role': 'user', 'content': 'Create the phrases now.'},
    ];
    try {
      for (final m in _models) {
        final raw = await _tryModel(m, messages);
        if (raw == null) continue;
        try {
          final phrases = drillPhrasesFromJson(
            jsonDecode(raw) as Map<String, dynamic>,
          );
          if (phrases.isNotEmpty) return phrases;
        } catch (_) {
          continue;
        }
      }
    } catch (_) {}
    return fallbackDrillPhrases(profile.targetLanguage, stage: stage);
  }
  @override
  String? memory;

  @override
  bool comprehensionFocus = false;

  @override
  Future<MemoryUpdate?> updateMemory({
    required String? previous,
    required StudentProfile profile,
    String? lessonNote,
  }) async {
    final exchanges = _history.exchanges;
    if (exchanges.isEmpty) return null;

    // Roda em segundo plano: não altera o debug da conversa.
    final error = lastError, model = lastModel, duration = lastDuration;
    try {
      final messages = [
        {
          'role': 'system',
          'content': memoryUpdateInstructions(profile.targetLanguage),
        },
        {'role': 'user', 'content': memoryUpdateMessage(previous, exchanges, lessonNote: lessonNote)},
      ];
      for (final m in _models) {
        final raw = await _tryModel(m, messages);
        if (raw == null) continue;
        try {
          return memoryFromJson(jsonDecode(raw) as Map<String, dynamic>);
        } catch (_) {
          continue;
        }
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      lastError = error;
      lastModel = model;
      lastDuration = duration;
    }
  }

  /// Devolve o JSON da resposta, ou null se o modelo estiver indisponível
  /// no momento (sobrecarga, limite, fora do ar). Erros definitivos, como
  /// chave inválida, lançam exceção.
  Future<String?> _tryModel(
      String model, List<Map<String, String>> messages) async {
    final body = jsonEncode({
      'model': model,
      'messages': messages,
      'temperature': 0.7,
      'max_tokens': 800,
      'response_format': {'type': 'json_object'},
      'reasoning_effort': 'low',
    });

    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse(_endpoint),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $_apiKey',
            },
            body: body,
          )
          .timeout(_timeout);
    } on TimeoutException {
      lastError = 'tempo esgotado ($model)';
      return null;
    }

    if (response.statusCode == 200) {
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      return data['choices'][0]['message']['content'] as String? ?? '';
    }

    final code = response.statusCode;
    if (code == 429 || code == 404 || code >= 500) {
      lastError = 'HTTP $code ($model)';
      return null;
    }
    throw Exception('HTTP $code');
  }
}
