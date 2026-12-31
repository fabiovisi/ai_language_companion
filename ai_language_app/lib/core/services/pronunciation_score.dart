import 'dart:math';

/// Quanto o reconhecimento entendeu da frase que o aluno tentou repetir.
///
/// É uma nota de CLAREZA, não de pronúncia fonética: o Whisper entende bem
/// sotaques, então ela pega palavras trocadas, engolidas ou ditas de um jeito
/// que muda a palavra; não pega um "r" um pouco diferente.
enum RepetitionLevel { excellent, good, almost, again }

class RepetitionScore {
  /// 0 a 100.
  final int percent;

  /// Palavras da frase que não foram entendidas.
  final List<String> missed;

  /// Palavras entendidas só em parte (quase iguais).
  final List<String> almost;

  const RepetitionScore({
    required this.percent,
    this.missed = const [],
    this.almost = const [],
  });

  /// Com alguma palavra não dita, no máximo "quase": "Here is the nearest
  /// post" no lugar de "Where is the nearest bus?" dava 72% e contava como
  /// acerto, com uma palavra inteira trocada.
  RepetitionLevel get level => percent >= 90 && missed.isEmpty
      ? RepetitionLevel.excellent
      : percent >= 70 && missed.isEmpty
          ? RepetitionLevel.good
          : percent >= 45
              ? RepetitionLevel.almost
              : RepetitionLevel.again;

  /// Acerto: nota boa e nenhuma palavra perdida.
  bool get isHit =>
      level == RepetitionLevel.excellent || level == RepetitionLevel.good;

  /// Palavras para treinar: as não entendidas e as quase.
  List<String> get toPractice => [...missed, ...almost];
}

/// Compara a frase [target] com o que o reconhecimento entendeu ([heard]).
/// Ignora maiúsculas, pontuação e acentos, e aceita palavras quase iguais
/// (uma letra de diferença) como meio acerto.
RepetitionScore scoreRepetition(String target, String heard) {
  final targetWords = _words(target);
  final heardWords = _words(heard);
  if (targetWords.isEmpty) return const RepetitionScore(percent: 0);
  if (heardWords.isEmpty) {
    return RepetitionScore(
        percent: 0, missed: [for (final w in targetWords) w.shown]);
  }

  final n = targetWords.length, m = heardWords.length;
  // Valor de casar a palavra i da frase com a palavra j do que foi dito:
  // 1 = igual, 0,5 = quase igual, 0 = não casa. (Era 0,6: uma letra pode
  // mudar a palavra, como "where" e "here".)
  double weight(int i, int j) {
    final a = targetWords[i].norm, b = heardWords[j].norm;
    if (a == b) return 1;
    final tolerance = a.length >= 8 ? 2 : (a.length >= 5 ? 1 : 0);
    return tolerance > 0 && _distance(a, b) <= tolerance ? 0.5 : 0;
  }

  // Alinhamento que mantém a ordem e soma o maior valor possível.
  final dp = List.generate(n + 1, (_) => List.filled(m + 1, 0.0));
  for (var i = 1; i <= n; i++) {
    for (var j = 1; j <= m; j++) {
      final w = weight(i - 1, j - 1);
      dp[i][j] = max(
        max(dp[i - 1][j], dp[i][j - 1]),
        w > 0 ? dp[i - 1][j - 1] + w : 0,
      );
    }
  }

  // Volta pelo alinhamento para saber quais palavras casaram.
  final missed = <String>[], almost = <String>[];
  final matched = List.filled(n, 0.0);
  var i = n, j = m;
  while (i > 0 && j > 0) {
    final w = weight(i - 1, j - 1);
    if (w > 0 && (dp[i][j] - (dp[i - 1][j - 1] + w)).abs() < 1e-9) {
      matched[i - 1] = w;
      i--;
      j--;
    } else if (dp[i - 1][j] >= dp[i][j - 1]) {
      i--;
    } else {
      j--;
    }
  }
  var total = 0.0, hits = 0;
  for (var k = 0; k < n; k++) {
    total += matched[k];
    if (matched[k] == 1) {
      hits++;
    } else if (matched[k] > 0) {
      almost.add(targetWords[k].shown);
      hits++;
    } else {
      missed.add(targetWords[k].shown);
    }
  }

  // Palavras a mais ("uh", repetições, outra frase): tiram até 20%.
  // Uma palavra trocada por outra já aparece como "não entendida": só pune as
  // que sobram além das trocas.
  final extra = max(0, (m - hits) - missed.length);
  final penalty = min(0.2, extra * 0.04);
  final percent = (total / n * (1 - penalty) * 100).round().clamp(0, 100);
  return RepetitionScore(percent: percent, missed: missed, almost: almost);
}

class _Word {
  final String shown; // como aparece na frase
  final String norm; // para comparar
  const _Word(this.shown, this.norm);
}

const _accentsFrom = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
const _accentsTo = 'aaaaaeeeeiiiiooooouuuucn';

String _normalize(String s) {
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    final i = _accentsFrom.indexOf(ch);
    b.write(i >= 0 ? _accentsTo[i] : ch);
  }
  // O apóstrofo some dentro da palavra: "don't" = "dont".
  return b.toString().replaceAll(RegExp("['’]"), '');
}

List<_Word> _words(String text) => [
      for (final raw in text.split(RegExp(r'\s+')))
        if (_normalize(raw).replaceAll(RegExp(r'[^a-z0-9]'), '').isNotEmpty)
          _Word(
            raw.replaceAll(RegExp(r"^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$", unicode: true), ''),
            _normalize(raw).replaceAll(RegExp(r'[^a-z0-9]'), ''),
          ),
    ];

// Distância de edição entre duas palavras (trocas, faltas e sobras de letras).
int _distance(String a, String b) {
  if (a == b) return 0;
  if ((a.length - b.length).abs() > 2) return 3;
  var prev = List.generate(b.length + 1, (k) => k);
  for (var i = 1; i <= a.length; i++) {
    final cur = List.filled(b.length + 1, 0);
    cur[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      cur[j] = min(min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + cost);
    }
    prev = cur;
  }
  return prev[b.length];
}
