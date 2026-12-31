import '../models/student_profile.dart';

/// As fases do exercício "Repetir frases": começa com palavras soltas e vai
/// até frases longas. Avança de fase com [DrillProgress.hitsToAdvance]
/// acertos.
enum DrillStage {
  oneWord(
    'Uma palavra',
    'ONE single word each (a common noun, verb or adjective). Exactly one word, no articles.',
    1,
    1,
  ),
  twoWords(
    'Duas palavras',
    'TWO-word expressions each, common in conversation (for example "good morning", "thank you", "big house").',
    2,
    2,
  ),
  threeWords(
    'Três palavras',
    'THREE-word expressions each (for example "a cold drink", "see you soon", "I am tired").',
    3,
    3,
  ),
  shortPhrase(
    'Frases curtas',
    'short phrases of 4 to 6 words each, simple and very common.',
    4,
    6,
  ),
  mediumPhrase(
    'Frases médias',
    'phrases of 7 to 10 words each, natural and useful in real conversations.',
    7,
    10,
  ),
  longPhrase(
    'Frases longas',
    'longer phrases of 11 to 15 words each, joining two ideas with words like because, when, but or so.',
    11,
    15,
  );

  const DrillStage(this.label, this.rule, this.minWords, this.maxWords);

  /// Nome da fase em português, para a tela e para a fala.
  final String label;

  /// Como a IA deve criar os itens desta fase (enviado em inglês).
  final String rule;
  final int minWords;
  final int maxWords;

  /// 1 a 6.
  int get number => index + 1;
  static int get count => values.length;

  DrillStage? get next =>
      index + 1 < values.length ? values[index + 1] : null;

  /// Para o aviso de mudança de fase: "uma palavra", "frases curtas"...
  String get spoken => label.toLowerCase();
}

/// Fase inicial pelo nível do aluno (na primeira vez num idioma).
DrillStage startStageFor(CefrLevel level) => switch (level) {
      CefrLevel.a1 || CefrLevel.a2 => DrillStage.oneWord,
      CefrLevel.b1 => DrillStage.threeWords,
      CefrLevel.b2 => DrillStage.shortPhrase,
      _ => DrillStage.mediumPhrase,
    };

/// Fim de uma rodada: quantos acertou, se passou (7 de 10) e se mudou de fase
/// (na última fase, passar não muda nada).
typedef DrillRoundEnd = ({int hits, bool passed, bool advanced});

/// Onde o aluno está no exercício, por idioma.
///
/// Regra (pedida pelo dono, para ter dificuldade): o exercício anda em
/// rodadas de [roundSize] itens. Só passa de fase quem acerta [passHits] (70%)
/// numa mesma rodada; senão, outra rodada na mesma fase. Cada item conta uma
/// vez só: o acerto é a PRIMEIRA tentativa (a segunda, mais devagar, é só
/// treino), e pular conta como erro. Toda vez que o exercício abre, a rodada
/// começa do zero; só a fase fica guardada.
class DrillProgress {
  static const roundSize = 10;
  static const passHits = 7;

  /// Nota de clareza a partir da qual a repetição conta como acerto.
  static const hitScore = 70;

  final DrillStage stage;

  /// Resultados da rodada atual, na ordem (true = acerto).
  final List<bool> round;

  /// Itens avaliados no idioma, desde sempre.
  final int total;

  const DrillProgress({
    required this.stage,
    this.round = const [],
    this.total = 0,
  });

  int get hits => round.where((r) => r).length;
  int get misses => round.length - hits;

  /// Na última fase não há para onde avançar.
  bool get isLastStage => stage.next == null;

  /// Ainda dá para chegar aos [passHits] acertos nesta rodada?
  bool get canStillPass => hits + (roundSize - round.length) >= passHits;

  /// Registra um item (acerto ou erro). No décimo, fecha a rodada: com 7
  /// acertos passa de fase; senão, a rodada recomeça na mesma fase.
  ({DrillProgress progress, DrillRoundEnd? end}) record(bool hit) {
    final results = [...round, hit];
    if (results.length < roundSize) {
      return (
        progress:
            DrillProgress(stage: stage, round: results, total: total + 1),
        end: null,
      );
    }
    final h = results.where((r) => r).length;
    final passed = h >= passHits;
    final nextStage = passed ? stage.next : null;
    return (
      progress: DrillProgress(
          stage: nextStage ?? stage, round: const [], total: total + 1),
      end: (hits: h, passed: passed, advanced: nextStage != null),
    );
  }

  /// Só a fase (e o total) ficam guardados: a rodada recomeça ao abrir.
  Map<String, dynamic> toJson() => {'stage': stage.name, 'total': total};

  /// Null se o registro estiver ruim (o aluno recomeça pela fase do nível).
  static DrillProgress? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final stage = DrillStage.values
        .where((s) => s.name == json['stage'])
        .firstOrNull;
    if (stage == null) return null;
    final total = json['total'];
    return DrillProgress(
      stage: stage,
      total: total is int && total >= 0 ? total : 0,
    );
  }
}
