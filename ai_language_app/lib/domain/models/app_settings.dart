import 'session_config.dart';
import 'student_profile.dart';

/// Escolhas do aluno guardadas no aparelho entre uma sessão e outra.
class AppSettings {
  final String targetLanguage;
  final CefrLevel cefrLevel;
  final String? topic; // null = tema livre
  final SessionMode mode;
  final int intervalSeconds; // modo intervalado: 30, 60 ou 120
  final SpeechRate speechRate;
  final bool showDebugInfo;
  /// Modo só áudio: o texto da fala da IA fica escondido (toque para ver).
  final bool hideAiText;

  /// Quanto a IA corrige (relaxado, equilibrado ou rigoroso).
  final CorrectionRigor rigor;

  /// Reconhece a fala no próprio aparelho (sem limite de uso). Sem o modelo
  /// baixado, a aula usa a nuvem.
  final bool localStt;

  const AppSettings({
    this.targetLanguage = 'Inglês',
    this.cefrLevel = CefrLevel.a2,
    this.topic,
    this.mode = SessionMode.continuous,
    this.intervalSeconds = defaultSpacedIntervalSeconds,
    this.speechRate = SpeechRate.normal,
    this.showDebugInfo = false,
    this.hideAiText = false,
    this.rigor = CorrectionRigor.balanced,
    this.localStt = true,
  });

  AppSettings copyWith({
    String? targetLanguage,
    CefrLevel? cefrLevel,
    String? Function()? topic, // função para permitir voltar a null
    SessionMode? mode,
    int? intervalSeconds,
    SpeechRate? speechRate,
    bool? showDebugInfo,
    bool? hideAiText,
    CorrectionRigor? rigor,
    bool? localStt,
  }) =>
      AppSettings(
        targetLanguage: targetLanguage ?? this.targetLanguage,
        cefrLevel: cefrLevel ?? this.cefrLevel,
        topic: topic != null ? topic() : this.topic,
        mode: mode ?? this.mode,
        intervalSeconds: intervalSeconds ?? this.intervalSeconds,
        speechRate: speechRate ?? this.speechRate,
        showDebugInfo: showDebugInfo ?? this.showDebugInfo,
        hideAiText: hideAiText ?? this.hideAiText,
        rigor: rigor ?? this.rigor,
        localStt: localStt ?? this.localStt,
      );

  Map<String, dynamic> toJson() => {
        'targetLanguage': targetLanguage,
        'cefrLevel': cefrLevel.name,
        'topic': topic,
        'mode': mode.name,
        'intervalSeconds': intervalSeconds,
        'speechRate': speechRate.name,
        'showDebugInfo': showDebugInfo,
        'hideAiText': hideAiText,
        'rigor': rigor.name,
        'localStt': localStt,
      };

  /// Lê o que foi guardado. Valores ausentes ou desconhecidos (ex.: de uma
  /// versão antiga do app) voltam ao padrão, sem erro.
  factory AppSettings.fromJson(Map<String, dynamic> json) {
    const d = AppSettings();
    T byName<T extends Enum>(List<T> values, Object? name, T fallback) =>
        values.firstWhere((v) => v.name == name, orElse: () => fallback);
    final interval = json['intervalSeconds'];

    return AppSettings(
      targetLanguage: json['targetLanguage'] is String
          ? json['targetLanguage'] as String
          : d.targetLanguage,
      cefrLevel: byName(CefrLevel.values, json['cefrLevel'], d.cefrLevel),
      topic: json['topic'] is String ? json['topic'] as String : null,
      mode: byName(SessionMode.values, json['mode'], d.mode),
      intervalSeconds: spacedIntervalOptions.contains(interval)
          ? interval as int
          : d.intervalSeconds,
      speechRate: byName(SpeechRate.values, json['speechRate'], d.speechRate),
      showDebugInfo: json['showDebugInfo'] == true,
      hideAiText: json['hideAiText'] == true,
      rigor: byName(CorrectionRigor.values, json['rigor'], d.rigor),
      localStt: json['localStt'] != false,
    );
  }

  SessionConfig toSessionConfig() => SessionConfig(
        topic: topic,
        mode: mode,
        speechRate: speechRate,
        spacedInterval: Duration(seconds: intervalSeconds),
        rigor: rigor,
      );

  StudentProfile toStudentProfile() => StudentProfile(
        targetLanguage: targetLanguage,
        cefrLevel: cefrLevel,
        lastSessionConfig: toSessionConfig(),
      );
}
