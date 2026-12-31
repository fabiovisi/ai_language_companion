import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/core/services/pronunciation_score.dart';

void main() {
  const target = 'I usually go to the beach in the morning.';

  test('o caso do tablet: uma palavra trocada não é acerto', () {
    final s = scoreRepetition(
        'Where is the nearest bus?', 'Here is the nearest post');
    expect(s.missed, ['bus']);
    expect(s.almost, ['Where']);
    expect(s.isHit, isFalse); // antes: 72%, contava como acerto
    expect(s.level, isNot(RepetitionLevel.good));
    // Só uma letra a menos numa palavra longa, sem perder nenhuma: acerto.
    final ok = scoreRepetition(
        'I usually go to the beach in the morning.',
        'I usualy go to the beach in the morning');
    expect(ok.isHit, isTrue);
  });

  test('frase igual: 100%, mesmo com outra pontuação, maiúsculas e acentos', () {
    final s = scoreRepetition(target, 'i usually go to the beach in the morning');
    expect(s.percent, 100);
    expect(s.level, RepetitionLevel.excellent);
    expect(s.missed, isEmpty);
    expect(scoreRepetition('Voilà, ça va très bien !', 'voila ca va tres bien')
        .percent, 100);
    // O apóstrofo não atrapalha.
    expect(scoreRepetition("I don't know.", 'I dont know').percent, 100);
  });

  test('uma palavra a menos: lista a palavra que faltou', () {
    final s = scoreRepetition(target, 'I usually go to the beach in morning');
    expect(s.missed, ['the']); // uma das duas ocorrências de "the"
    expect(s.percent, inInclusiveRange(85, 90));
  });

  test('palavra quase igual vale meio acerto e entra em "quase"', () {
    // "learnd" por "learned": uma letra de diferença.
    final s = scoreRepetition('I learned it yesterday', 'I learnd it yesterday');
    expect(s.almost, ['learned']);
    expect(s.missed, isEmpty);
    expect(s.percent, inInclusiveRange(85, 95));
    expect(s.toPractice, ['learned']);
  });

  test('palavra errada de verdade não conta', () {
    final s = scoreRepetition('I went to the park', 'I want to the park');
    expect(s.missed, ['went']);
    expect(s.percent, 80);
  });

  test('nada entendido: zero, e todas as palavras para treinar', () {
    final s = scoreRepetition('Good morning everyone', '');
    expect(s.percent, 0);
    expect(s.level, RepetitionLevel.again);
    expect(s.missed, ['Good', 'morning', 'everyone']);
  });

  test('outra frase: nota baixa', () {
    final s = scoreRepetition(target, 'Where is the train station please');
    expect(s.percent, lessThan(30));
    expect(s.level, RepetitionLevel.again);
  });

  test('palavras na ordem errada perdem pontos', () {
    final ordered = scoreRepetition('the red car is fast', 'the red car is fast');
    final shuffled = scoreRepetition('the red car is fast', 'fast is car red the');
    expect(ordered.percent, 100);
    expect(shuffled.percent, lessThan(60));
  });

  test('palavras a mais tiram pontos, até um limite', () {
    final clean = scoreRepetition('I like coffee', 'I like coffee');
    final extra = scoreRepetition(
        'I like coffee', 'uh I like uh coffee you know really');
    expect(clean.percent, 100);
    expect(extra.percent, lessThan(clean.percent));
    expect(extra.percent, greaterThanOrEqualTo(80)); // o corte máximo é 20%
  });

  test('níveis pela nota', () {
    expect(const RepetitionScore(percent: 95).level, RepetitionLevel.excellent);
    expect(const RepetitionScore(percent: 75).level, RepetitionLevel.good);
    expect(const RepetitionScore(percent: 50).level, RepetitionLevel.almost);
    expect(const RepetitionScore(percent: 20).level, RepetitionLevel.again);
  });

  test('frase vazia não quebra', () {
    expect(scoreRepetition('', 'hello').percent, 0);
    expect(scoreRepetition('...', 'hello').percent, 0);
  });
}
