import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/core/services/speech_segments.dart';
import 'package:ai_language_app/domain/models/correction.dart';

void main() {
  test('correção em três blocos: o que errou, o que disse e o certo', () {
    final text = composeCorrection(
      explanation: 'O verbo está no presente, mas a ação já aconteceu.',
      said: 'Yesterday I go to the park',
      correct: 'Yesterday I went to the park.',
    );
    final parts = splitTargetLanguage(text);
    // Português (explicação + "Você disse:"), a frase dita, português, a certa.
    expect(parts.map((p) => p.target).toList(), [false, true, false, true]);
    expect(parts[0].text, startsWith('O verbo'));
    expect(parts[0].text, endsWith('Você disse:'));
    expect(parts[1].text, 'Yesterday I go to the park');
    expect(parts[2].text, 'O certo é assim:');
    expect(parts[3].text, 'Yesterday I went to the park.');
  });

  test('sem a frase do aluno, só a explicação e o certo', () {
    final parts = splitTargetLanguage(composeCorrection(
        explanation: 'Faltou o artigo.', said: '  ', correct: 'I have a car.'));
    expect(parts.map((p) => p.text).toList(),
        ['Faltou o artigo.\nO certo é assim:', 'I have a car.']);
  });

  test('chaves vindas da IA não quebram os blocos', () {
    final text = composeCorrection(
        explanation: 'Faltou o artigo.',
        said: '{I have car}',
        correct: '{I have a car.}');
    expect(targetWords(text), ['I have car', 'I have a car.']);
  });

  test('o caso do teste no tablet: corta a parte que cita as palavras', () {
    const said = 'Yesterday I walk to the park and see a dog';
    const correct = 'Yesterday I walked to the park and saw a dog.';
    expect(
      cleanExplanation(
          'Use o passado para ações passadas: troque "walk" por "walked" e '
          '"see" por "saw".',
          said: said,
          correct: correct),
      'Use o passado para ações passadas.',
    );
    // Cita uma palavra mesmo sem aspas nem dois-pontos: vira a padrão.
    expect(
        cleanExplanation('Use walked no lugar.', said: said, correct: correct),
        isNull);
    // Só português, sem citar nada: fica como veio.
    expect(
        cleanExplanation('Faltou o artigo antes do substantivo.',
            said: 'I have car', correct: 'I have a car.'),
        'Faltou o artigo antes do substantivo.');
  });

  test('o caso do tablet: só a frase corrigida entra em "Você disse"', () {
    const said = "Let's say something. Yesterday I go to the park.";
    const correct = 'Yesterday I went to the park.';
    final focused = focusOnCorrected(said, correct);
    expect(focused, 'Yesterday I go to the park.');
    expect(changedWords(focused, correct), ['go']);
    // Uma frase só: fica como veio.
    expect(focusOnCorrected('I go to the park', 'I went to the park.'),
        'I go to the park');
    // Duas frases corrigidas juntas: ficam as duas.
    expect(
        focusOnCorrected('I has a dog. He like bones.',
            'I have a dog. He likes bones.'),
        'I has a dog. He like bones.');
    // O caso do tablet: uma introdução antes do trecho corrigido.
    const coffee = 'I tried do say. I love coffee any time on the day.';
    const coffeeRight = 'I love coffee any time of the day.';
    final focusedCoffee = focusOnCorrected(coffee, coffeeRight);
    expect(focusedCoffee, 'I love coffee any time on the day.');
    expect(changedWords(focusedCoffee, coffeeRight), ['on']);
    expect(changedWords(coffeeRight, focusedCoffee), ['of']);
    // Mesmo sem o ponto no meio.
    expect(
        focusOnCorrected('I tried to say I love coffee any time on the day',
            coffeeRight),
        'I love coffee any time on the day');
    // A palavra trocada no começo continua.
    expect(focusOnCorrected('Goed to school yesterday.',
            'Went to school yesterday.'),
        'Goed to school yesterday.');
    // Nada em comum: a fala inteira.
    expect(focusOnCorrected('Hello there. Nice day.', 'I went home.'),
        'Hello there. Nice day.');
  });

  test('o caso do tablet: nome de gramática em inglês vira português', () {
    expect(
      cleanExplanation('Use o gerúndio após o verbo to be.',
          said: 'I am go to work', correct: 'I am going to work.'),
      'Use o gerúndio após o verbo.',
    );
    expect(translateGrammarTerms('Use o simple past aqui.'),
        'Use o passado aqui.');
    expect(translateGrammarTerms('Use a forma -ing depois de gostar.'),
        'Use a forma no gerúndio depois de gostar.');
    // Uma palavra em inglês que não dá para trocar: vira a padrão.
    expect(
        cleanExplanation('Falta o auxiliar did na pergunta.',
            said: 'You went there?', correct: 'Did you go there?'),
        isNull);
    // As explicações padrão e a dica passam no filtro mais estrito.
    for (final type in ErrorType.values) {
      expect(hasEnglishWord(genericExplanation(type)), isFalse);
    }
    expect(hasEnglishWord('Faltou o artigo antes do substantivo.'), isFalse);
  });

  test('palavras que mudam, nas duas frases', () {
    const said = 'Yesterday I walk to the park and see a dog';
    const correct = 'Yesterday I walked to the park and saw a dog.';
    expect(changedWords(said, correct), ['walk', 'see']);
    expect(changedWords(correct, said), ['walked', 'saw']);
    expect(changedWords('I have car', 'I have a car.'), isEmpty);
    expect(changedWords('I have a car.', 'I have car'), ['a']);
  });

  test('explicação misturada não serve; a padrão é só português', () {
    expect(isNativeOnly('Faltou o artigo antes do substantivo.'), isTrue);
    expect(isNativeOnly('O passado de {go} é {went}.'), isFalse);
    expect(isNativeOnly('Use the past tense instead of the present.'), isFalse);
    expect(isNativeOnly('  '), isFalse);
    for (final type in ErrorType.values) {
      expect(isNativeOnly(genericExplanation(type)), isTrue);
    }
  });
}
