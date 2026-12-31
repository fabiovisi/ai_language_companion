/// Repetições de quem está pensando ("I I went", "the, the park", "I went I
/// went"). Não são erro de língua: o app as tira antes de mandar a fala à IA
/// (para ela não corrigir) e marca a frase com o ícone de atenção.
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

/// O que aparece ao tocar numa frase com palavras repetidas (ícone de
/// atenção). Em português, sem citar as palavras.
const hesitationTip =
    'Você repetiu algumas palavras enquanto pensava. Isso é comum, mas tente '
    'fazer a pausa em silêncio, sem repetir.';
