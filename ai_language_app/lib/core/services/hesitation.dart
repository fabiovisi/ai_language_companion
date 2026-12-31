/// Repetições de quem está pensando ("I I went", "the, the park", "I went I
/// went"). Não são erro de língua: o app as tira antes de mandar a fala à IA
/// (para ela não corrigir) e, de vez em quando, dá uma dica ao aluno.
library;

// Palavras que se repetem de propósito numa conversa ("very very good",
// "no no", "bye bye"): não contam como hesitação.
const _intentional = {'very', 'so', 'really', 'no', 'bye', 'ha', 'yes'};

final _repeated = RegExp(
  r"\b([\p{L}']+(?:\s+[\p{L}']+)?)(?:[\s,.…-]+\1\b)+",
  caseSensitive: false,
  unicode: true,
);

/// Resultado: a fala sem as repetições e se havia alguma.
typedef Hesitation = ({String text, bool found});

/// Tira as palavras (ou pares de palavras) repetidas em seguida, mantendo
/// uma. Ex.: 'I I went to the, the park' → 'I went to the park'.
Hesitation removeHesitations(String text) {
  var found = false;
  var result = text;
  // Repete até não sobrar nada (ex.: "I I I").
  for (var i = 0; i < 3; i++) {
    final next = result.replaceAllMapped(_repeated, (m) {
      final unit = m.group(1)!;
      if (_intentional.contains(unit.toLowerCase())) return m.group(0)!;
      found = true;
      return unit;
    });
    if (next == result) break;
    result = next;
  }
  return (text: result.replaceAll(RegExp(r'\s{2,}'), ' ').trim(), found: found);
}

/// Dica falada em português (sem citar as palavras, para não misturar
/// idiomas na mesma frase).
const hesitationTip =
    'Dica: você repetiu algumas palavras enquanto pensava. Isso é comum, '
    'mas tente fazer a pausa em silêncio, sem repetir.';

/// Quando dar a dica: na primeira repetição e, depois, no máximo a cada
/// [every] falas, para não virar cobrança.
class HesitationCoach {
  HesitationCoach({this.every = 4});
  final int every;
  int _sinceTip = -1; // -1: ainda não deu nenhuma dica

  /// Conta uma fala; true quando é hora da dica.
  bool shouldTip({required bool found}) {
    if (_sinceTip >= 0) _sinceTip++;
    if (!found) return false;
    if (_sinceTip == -1 || _sinceTip >= every) {
      _sinceTip = 0;
      return true;
    }
    return false;
  }
}
