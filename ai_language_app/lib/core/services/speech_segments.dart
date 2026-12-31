import '../../domain/models/correction.dart';

// Marcador de idioma nas falas da IA no idioma nativo (instrução de correção
// e ajuda): as palavras do idioma da aula vêm entre chaves, {like}. Aspas
// continuam sendo destaque comum, falado na voz do idioma nativo:
//   A palavra {like} significa "gostar".
// As chaves não são usadas pela IA em texto comum, só porque as instruções
// mandam; por isso não se confundem com as traduções.

/// Trecho de texto para a voz. [target] indica que estava entre chaves
/// (idioma da aula).
typedef SpeechSegment = ({String text, bool target});

final _braces = RegExp(r'\{([^{}]*)\}');
final _hasLetter = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// Divide o texto pelas chaves: fora delas, idioma nativo; dentro, idioma
/// da aula. Ex.: 'A palavra {like} significa "gostar".' →
/// [A palavra] [like] [significa "gostar".]
List<SpeechSegment> splitTargetLanguage(String text) {
  final segments = <SpeechSegment>[];
  void add(String part, bool target) {
    // Sem pontuação solta no início (ex.: o ponto depois de "{went}.").
    final trimmed = part.trim().replaceFirst(RegExp(r'^[.,;:!?)\]]+\s*'), '');
    // Ignora trechos só com pontuação (ex.: o ponto final depois das chaves).
    if (_hasLetter.hasMatch(trimmed)) {
      segments.add((text: trimmed, target: target));
    }
  }

  var last = 0;
  for (final m in _braces.allMatches(text)) {
    add(text.substring(last, m.start), false);
    add(m.group(1)!, true);
    last = m.end;
  }
  add(text.substring(last), false);
  return segments;
}

// Palavras muito comuns em inglês e quase inexistentes em português: servem
// para notar uma explicação escrita em inglês fora das chaves.
const _englishMarkers = {
  'the', 'is', 'are', 'was', 'were', 'you', 'your', 'instead', 'of', 'for',
  'with', 'should', 'when', 'this', 'that', 'it', 'and', 'to', 'say', 'try',
  'means', 'mean', 'word', 'verb', 'tense', 'past', 'present', 'correct',
  'wrong', 'times', 'day', 'not', 'because', 'like', 'in', 'at', 'on',
  // (nada de "use" e "do", que também são palavras em português)
  'i', 'my', 'we', 'they', 'he', 'she', 'have', 'has', 'does',
  'go', 'went', 'usually', 'afternoon', 'morning', 'evening', 'sentence',
  'phrase', 'which', 'what', 'here', 'there', 'after', 'before',
};


/// True quando o texto FORA das chaves parece estar em inglês (a IA escreveu
/// a explicação em inglês, e não no idioma nativo). As palavras entre chaves
/// são do idioma da aula e não contam.
bool looksEnglishOutsideBraces(String text) {
  final outside = text.replaceAll(_braces, ' ').toLowerCase();
  final words = RegExp(r"[\p{L}']+", unicode: true)
      .allMatches(outside)
      .map((m) => m.group(0)!)
      .toList();
  // Basta um trecho em inglês: a instrução pode vir misturada, com partes em
  // português (ex.: 'Use "in" instead of "at" for times of day. Diga: ...').
  // As palavras da lista não existem em português, então 2 já indicam inglês.
  final english = words.where(_englishMarkers.contains).length;
  return english >= 2;
}

/// Instrução de correção simples, em português, usada quando a da IA veio em
/// inglês e não pôde ser reescrita.
String fallbackInstruction(String correctForm) =>
    'O certo é assim. Tente dizer: {$correctForm}';

// — Correção em blocos (níveis A1 a B2) —
// Para não misturar idiomas na mesma frase, a correção é falada em três
// blocos: o que errou (só português), o que o aluno disse e a forma certa
// (na voz do idioma da aula).

/// Explicação padrão, só em português, pelo tipo do erro. Usada quando a da
/// IA vem com palavras do idioma da aula ou em inglês.
String genericExplanation(ErrorType type) => switch (type) {
      ErrorType.grammar => 'Tem um erro de gramática nessa frase.',
      ErrorType.vocabulary => 'Uma das palavras não está certa nessa frase.',
      ErrorType.contextualUsage => 'A frase não combina bem com a situação.',
      ErrorType.pronunciation => 'Uma das palavras não ficou clara.',
    };

/// A explicação só serve se estiver toda em português: sem chaves (palavras
/// do idioma da aula) e sem cara de inglês.
bool isNativeOnly(String text) =>
    text.trim().isNotEmpty &&
    !text.contains('{') &&
    !looksEnglishOutsideBraces(text);

// Palavras curtas que existem nos dois idiomas: não servem para notar que a
// explicação citou a frase (ex.: o artigo "a").
const _sharedShortWords = {
  'a', 'o', 'e', 'as', 'os', 'de', 'do', 'da', 'no', 'na', 'em', 'um', 'se',
  'me', 'te', 'por', 'com', 'que', 'mas', 'para',
};

List<String> _words(String text) => RegExp(r"[\p{L}\p{N}']+", unicode: true)
    .allMatches(text.toLowerCase())
    .map((m) => m.group(0)!)
    .toList();

/// Palavras de [sentence] que não aparecem em [other]: na frase do aluno, as
/// erradas; na frase certa, as que entraram no lugar. Sem diferenciar
/// maiúsculas. Ex.: ('I walk', 'I walked') → ['walk'].
List<String> changedWords(String sentence, String other) {
  final otherWords = _words(other).toSet();
  final seen = <String>{};
  return [
    for (final w in _words(sentence))
      if (!otherWords.contains(w) && seen.add(w)) w,
  ];
}

/// A parte da fala do aluno que a correção corrige. A fala pode ter palavras
/// antes ou depois do trecho corrigido (ex.: "I tried to say I love coffee
/// any time on the day", com a correção "I love coffee any time of the day"):
/// elas não aparecem, para não serem destacadas como erro.
///
/// Alinha as palavras das duas frases (maior sequência em comum) e corta o
/// que sobra nas pontas. Se a frase certa começa (ou termina) com palavras
/// trocadas, as da fala no mesmo lugar ficam (ex.: "Goed to school" →
/// "Went to school" mantém "Goed"). Sem nada em comum, a fala inteira.
String focusOnCorrected(String said, String correct) {
  final saidMatches =
      RegExp(r"[\p{L}\p{N}']+", unicode: true).allMatches(said).toList();
  final s = [for (final m in saidMatches) m.group(0)!.toLowerCase()];
  final c = _words(correct);
  final n = s.length, k = c.length;
  if (n == 0 || k == 0) return said.trim();

  // dp[i][j]: tamanho da maior sequência em comum entre s[i..] e c[j..].
  final dp = List.generate(n + 1, (_) => List.filled(k + 1, 0));
  for (var i = n - 1; i >= 0; i--) {
    for (var j = k - 1; j >= 0; j--) {
      dp[i][j] = s[i] == c[j]
          ? dp[i + 1][j + 1] + 1
          : (dp[i + 1][j] > dp[i][j + 1] ? dp[i + 1][j] : dp[i][j + 1]);
    }
  }
  if (dp[0][0] == 0) return said.trim();

  // Percorre o alinhamento preferindo as palavras mais à frente na fala: o
  // trecho corrigido costuma vir depois de uma introdução ("I tried to say").
  int? firstS, firstC, lastS, lastC;
  var i = 0, j = 0;
  while (i < n && j < k) {
    if (s[i] == c[j] && dp[i + 1][j] != dp[i][j]) {
      firstS ??= i;
      firstC ??= j;
      lastS = i;
      lastC = j;
      i++;
      j++;
    } else if (dp[i + 1][j] == dp[i][j]) {
      i++;
    } else {
      j++;
    }
  }
  final start = (firstS! - firstC!).clamp(0, n - 1);
  final end = (lastS! + (k - 1 - lastC!)).clamp(start, n - 1);

  var stop = saidMatches[end].end;
  // Mantém a pontuação final logo depois da última palavra.
  final tail = RegExp(r'^[.!?]+').firstMatch(said.substring(stop));
  if (tail != null) stop += tail.end;
  return said.substring(saidMatches[start].start, stop).trim();
}

// Nomes de gramática em inglês que a IA às vezes usa na explicação em
// português, trocados por palavras simples (a voz em português lia "to be"
// errado). O app é para praticar, não para ensinar gramática: basta dizer
// "o verbo", "o passado". Os mais longos primeiro, para "verbo to be" não
// virar "verbo o verbo".
const _grammarTerms = [
  ('present perfect continuous', 'passado'),
  ('present perfect', 'passado'),
  ('past perfect', 'passado'),
  ('present continuous', 'gerúndio'),
  ('present progressive', 'gerúndio'),
  ('past continuous', 'gerúndio no passado'),
  ('simple present', 'presente'),
  ('present simple', 'presente'),
  ('simple past', 'passado'),
  ('past simple', 'passado'),
  ('simple future', 'futuro'),
  ('past participle', 'particípio'),
  ('verbo to be', 'verbo'),
  ('o to be', 'o verbo'),
  ('to be', 'o verbo'),
  ('forma -ing', 'forma no gerúndio'),
  ('-ing', 'gerúndio'),
  ('gerund', 'gerúndio'),
  ('infinitive', 'infinitivo'),
];

/// Troca os nomes de gramática em inglês por palavras simples em português.
/// Ex.: 'Use o gerúndio após o verbo to be.' →
/// 'Use o gerúndio após o verbo.'
String translateGrammarTerms(String text) {
  var t = text;
  for (final (english, portuguese) in _grammarTerms) {
    t = t.replaceAll(
        RegExp('(?<![\\p{L}-])${RegExp.escape(english)}(?![\\p{L}])',
            caseSensitive: false, unicode: true),
        portuguese);
  }
  return t;
}

// Palavras de gramática em inglês que, sozinhas, já indicam inglês na
// explicação (além das de [_englishMarkers]).
const _englishGrammarWords = {
  'be', 'being', 'been', 'ing', 'did', 'will', 'would', 'could', 'simple',
  'perfect', 'continuous', 'progressive', 'gerund', 'infinitive', 'tense',
  'verb', 'past', 'present', 'future', 'article', 'preposition', 'auxiliary',
};

/// Alguma palavra em inglês fora das chaves, mesmo uma só. Mais estrito que
/// [looksEnglishOutsideBraces]: serve para a explicação da correção, que
/// deve ser toda em português.
bool hasEnglishWord(String text) => _words(text.replaceAll(_braces, ' '))
    .any((w) => _englishMarkers.contains(w) || _englishGrammarWords.contains(w));

/// Deixa só a explicação em português, sem citar palavras: troca os nomes
/// de gramática em inglês pelos em português, corta o que vem depois de ":"
/// ou ";" (onde a IA costuma citar "troque X por Y") e recusa o que ainda
/// tiver aspas, chaves, qualquer palavra em inglês ou palavras das frases.
/// Null: usar a explicação padrão.
String? cleanExplanation(String text,
    {required String said, required String correct}) {
  final quoted = {
    ...changedWords(said, correct),
    ...changedWords(correct, said),
  }.difference(_sharedShortWords);
  bool ok(String s) =>
      isNativeOnly(s) &&
      !hasEnglishWord(s) &&
      !RegExp(r'["“”«»]').hasMatch(s) &&
      !_words(s).any(quoted.contains);
  var t = translateGrammarTerms(text.trim());
  if (ok(t)) return t;
  t = t.split(RegExp(r'[:;]')).first.trim();
  if (t.isEmpty) return null;
  if (!RegExp(r'[.!?]$').hasMatch(t)) t = '$t.';
  return ok(t) ? t : null;
}

/// Junta os três blocos. As frases do aluno e a correta vão entre chaves, para
/// serem faladas na voz do idioma da aula. Sem a frase do aluno, só o certo.
String composeCorrection({
  required String explanation,
  required String said,
  required String correct,
}) {
  String clean(String s) => s.replaceAll(RegExp(r'[{}]'), '').trim();
  final saidText = clean(said);
  return [
    explanation.trim(),
    if (saidText.isNotEmpty) 'Você disse: {$saidText}.',
    // "O certo é assim": a voz engolia o "é" solto no fim do trecho.
    'O certo é assim: {${clean(correct)}}.',
  ].join('\n');
}

/// Texto para exibir na tela: as chaves viram aspas.
/// Ex.: 'A palavra {like} significa "gostar".' →
/// 'A palavra "like" significa "gostar".'
String displayText(String text) =>
    text.replaceAllMapped(_braces, (m) => '"${m.group(1)}"');

/// Palavras do idioma da aula marcadas no texto (entre chaves).
List<String> targetWords(String text) => _braces
    .allMatches(text)
    .map((m) => m.group(1)!.trim())
    .where((w) => w.isNotEmpty)
    .toList();

/// Divide [sentence] em trechos, marcando os que coincidem com alguma das
/// [words] (sem diferenciar maiúsculas), para destacá-los na tela.
List<({String text, bool highlight})> highlightWords(
    String sentence, List<String> words) {
  final escaped = (words.toSet().toList()
        ..sort((a, b) => b.length.compareTo(a.length))) // frases antes
      .where((w) => w.isNotEmpty)
      .map(RegExp.escape)
      .toList();
  if (escaped.isEmpty) return [(text: sentence, highlight: false)];

  final pattern = RegExp(
      r'(?<![\p{L}\p{N}])(' + escaped.join('|') + r')(?![\p{L}\p{N}])',
      caseSensitive: false,
      unicode: true);

  final parts = <({String text, bool highlight})>[];
  var last = 0;
  for (final m in pattern.allMatches(sentence)) {
    if (m.start > last) {
      parts.add((text: sentence.substring(last, m.start), highlight: false));
    }
    parts.add((text: m.group(0)!, highlight: true));
    last = m.end;
  }
  if (last < sentence.length) {
    parts.add((text: sentence.substring(last), highlight: false));
  }
  return parts;
}
