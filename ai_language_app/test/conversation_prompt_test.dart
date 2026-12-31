import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/core/services/conversation_prompt.dart';
import 'package:ai_language_app/core/services/conversation_service.dart';
import 'package:ai_language_app/domain/models/session_config.dart';
import 'package:ai_language_app/domain/models/student_profile.dart';

void main() {
  test('histórico guarda a resposta da IA sem campos vazios', () {
    const raw =
        '{"feedback": "Nice!", "question": "Where?", "help": "", "slower": false, "command": "", "hasError": false, "reaction": "", "instruction": "", "errorType": "", "correctForm": ""}';
    expect(compactJson(raw), '{"feedback":"Nice!","question":"Where?"}');
    // Com erro, os campos preenchidos continuam.
    expect(
        compactJson('{"hasError": true, "reaction": "Oh!", "slower": false}'),
        '{"hasError":true,"reaction":"Oh!"}');
    // Texto fora do formato volta como veio.
    expect(compactJson('não é json'), 'não é json');
  });

  test('frases do exercício de repetição: lê só o que vale', () {
    final phrases = drillPhrasesFromJson({
      'phrases': [
        {'text': ' Nice to meet you. ', 'meaning': 'Prazer em conhecer.'},
        {'text': '', 'meaning': 'vazia'},
        {'meaning': 'sem texto'},
        {'text': 'See you soon.'},
        'não é um item',
      ],
    });
    expect(phrases.map((p) => p.text), ['Nice to meet you.', 'See you soon.']);
    expect(phrases.first.meaning, 'Prazer em conhecer.');
    expect(phrases.last.meaning, isNull);
    // Fora do formato: lista vazia, sem quebrar.
    expect(drillPhrasesFromJson({'phrases': 'x'}), isEmpty);
    expect(drillPhrasesFromJson({}), isEmpty);
    // Limite de frases.
    expect(
      drillPhrasesFromJson({
        'phrases': [for (var i = 0; i < 30; i++) {'text': 'Phrase $i'}],
      }, max: 8).length,
      8,
    );
  });

  test('frases de reserva existem em todos os idiomas, com significado', () {
    for (final language in ['Inglês', 'Espanhol', 'Francês', 'Alemão', 'Italiano']) {
      final phrases = fallbackDrillPhrases(language);
      expect(phrases.length, greaterThanOrEqualTo(6), reason: language);
      expect(phrases.every((p) => p.text.isNotEmpty && p.meaning != null), isTrue,
          reason: language);
    }
    // Idioma desconhecido usa inglês.
    expect(fallbackDrillPhrases('Klingon').first.text, 'Nice to meet you.');
  });

  test('instruções do exercício pedem frases do nível, sem chaves', () {
    const profile = StudentProfile(
      targetLanguage: 'Inglês',
      cefrLevel: CefrLevel.a2,
      lastSessionConfig: SessionConfig(
          mode: SessionMode.continuous, speechRate: SpeechRate.normal),
    );
    final text = phraseDrillInstructions(
        profile,
        const SessionConfig(
            mode: SessionMode.continuous,
            speechRate: SpeechRate.normal,
            topic: 'Viagem'),
        6);
    expect(text, contains('Exactly 6 phrases'));
    expect(text, contains('Viagem'));
    expect(text, contains('3 to 7 words')); // nível A2: frases curtas
    expect(text, contains('no curly braces'));
  });

  test('perguntas de compreensão: raras por padrão, frequentes ao treinar a escuta', () {
    int checks({required bool focus}) {
      final styler = TurnStyler(random: Random(3));
      return [for (var i = 0; i < 2000; i++) styler.next(listeningFocus: focus)]
          .where((s) => s == TurnStyle.check)
          .length;
    }

    final normal = checks(focus: false) / 2000;
    final focused = checks(focus: true) / 2000;
    expect(normal, inInclusiveRange(0.08, 0.2)); // cerca de 1 em 8
    expect(focused, inInclusiveRange(0.25, 0.4)); // cerca de 3 em 10
    expect(focused, greaterThan(normal * 1.8));
    // O estilo de compreensão pede uma pergunta que confira o que foi dito.
    expect(withStyle('I like it', TurnStyle.check),
        contains('checks whether the student understood'));
  });

  test('rigor das correções muda a regra enviada à IA', () {
    const profile = StudentProfile(
      targetLanguage: 'Inglês',
      cefrLevel: CefrLevel.a2,
      lastSessionConfig: SessionConfig(
          mode: SessionMode.continuous, speechRate: SpeechRate.normal),
    );
    String rules(CorrectionRigor rigor) => conversationInstructions(
        profile,
        SessionConfig(
            mode: SessionMode.continuous,
            speechRate: SpeechRate.normal,
            rigor: rigor));
    expect(rules(CorrectionRigor.relaxed), contains('Be relaxed'));
    expect(rules(CorrectionRigor.balanced), contains('Be balanced'));
    expect(rules(CorrectionRigor.strict), contains('Be strict'));
    // As três regras são exclusivas e a correção é de uma coisa por vez.
    expect(rules(CorrectionRigor.strict), isNot(contains('Be relaxed')));
    expect(rules(CorrectionRigor.relaxed), contains('Correct ONE thing at a time'));
    // O nível entra na regra equilibrada.
    expect(rules(CorrectionRigor.balanced), contains('level A2'));
  });

  test('estilo da resposta: varia e nunca repete o anterior', () {
    final styler = TurnStyler(random: Random(7));
    final styles = [for (var i = 0; i < 200; i++) styler.next()];
    for (var i = 1; i < styles.length; i++) {
      expect(styles[i], isNot(styles[i - 1]));
    }
    expect(styles.toSet(), TurnStyle.values.toSet()); // todos aparecem
    // O comentário sem pergunta aparece com frequência.
    final remarks = styles.where((s) => s == TurnStyle.remark).length;
    expect(remarks, greaterThan(30));
  });

  test('estilo vai junto da fala, menos no silêncio e no "não entendi"', () {
    final styled = withStyle('I surf every day', TurnStyle.remark);
    expect(styled, startsWith('I surf every day\n[STYLE] '));
    expect(styled, contains('Do NOT ask a question'));
    expect(withoutStyle(styled), 'I surf every day');
    expect(withStyle('[SILENCE]', TurnStyle.story), '[SILENCE]');
    final notUnderstood = markUtterance("I don't understand.", isRetry: false);
    expect(withStyle(notUnderstood, TurnStyle.story), notUnderstood);
  });

  test('memória recebe a fala do aluno sem o estilo', () {
    final message = memoryUpdateMessage(null, [
      (user: withStyle('I love surfing', TurnStyle.story), model: '{}'),
    ]);
    expect(message, contains('Student: I love surfing\n'));
    expect(message, isNot(contains('[STYLE]')));
  });

  test('sem erro: separa retorno e pergunta', () {
    final turn = turnFromJson({
      'hasError': false,
      'feedback': 'That sounds great!',
      'question': 'What do you do on weekends?',
    }, 'I like the beach', 'Inglês');

    expect(turn.hasCorrection, isFalse);
    expect(turn.text, 'That sounds great!');
    expect(turn.followUp, 'What do you do on weekends?');
  });

  test('silêncio: só a pergunta, sem pausa', () {
    final turn = turnFromJson({
      'hasError': false,
      'feedback': '',
      'question': 'Do you like music?',
    }, '', 'Inglês');

    expect(turn.text, 'Do you like music?');
    expect(turn.followUp, isNull);
  });

  test('com erro: reação e instrução', () {
    final turn = turnFromJson({
      'hasError': true,
      'feedback': '',
      'question': '',
      'reaction': 'Can you say that again?',
      'instruction': 'Use "went".',
      'errorType': 'grammar',
      'correctForm': 'I went to the park.',
    }, 'I goed to the park', 'Inglês');

    expect(turn.hasCorrection, isTrue);
    expect(turn.text, 'Can you say that again?');
    expect(turn.instructionPt, 'Use "went".');
    expect(turn.followUp, isNull);
  });

  test('pedido de ajuda: explicação e pergunta mais simples', () {
    final turn = turnFromJson({
      'hasError': false,
      'feedback': '',
      'help': 'A palavra "commute" é o trajeto de casa para o trabalho.',
      'question': 'How long is your trip to work?',
    }, 'Essa frase tem palavras que não conheço', 'Inglês');

    expect(turn.isHelp, isTrue);
    expect(turn.hasCorrection, isFalse);
    expect(turn.text, contains('"commute"'));
    expect(turn.followUp, 'How long is your trip to work?');
  });

  test('"mais devagar": marca a próxima pergunta como mais lenta', () {
    final turn = turnFromJson({
      'hasError': false,
      'feedback': 'Sure!',
      'question': 'Where do you work?',
      'slower': true,
    }, 'Slower, please', 'Inglês');

    expect(turn.slower, isTrue);
    expect(turn.isHelp, isFalse);
  });

  test('marcadores da fala do aluno', () {
    expect(markUtterance('', isRetry: false), '[SILENCE]');
    expect(markUtterance('I went', isRetry: true), '[RETRY] I went');
    // Pedidos de ajuda não têm marcador: a IA os reconhece pelo sentido.
    expect(markUtterance('What does commute mean?', isRetry: false),
        'What does commute mean?');
    // "Não entendi essa frase" chega traduzido; o app avisa a IA.
    expect(markUtterance("I don't understand this phrase.", isRetry: false),
        "[NOT UNDERSTOOD] I don't understand this phrase.");
    expect(markUtterance("I didn't understand.", isRetry: true),
        "[RETRY] [NOT UNDERSTOOD] I didn't understand.");
    expect(markUtterance("I don't know.", isRetry: false), "I don't know.");
  });

  test('instruções explicam o pedido de ajuda no idioma nativo', () {
    final text = conversationInstructions(
      const StudentProfile(
        targetLanguage: 'Inglês',
        cefrLevel: CefrLevel.a2,
        lastSessionConfig: SessionConfig(
            mode: SessionMode.continuous, speechRate: SpeechRate.normal),
      ),
      const SessionConfig(
          mode: SessionMode.continuous, speechRate: SpeechRate.normal),
    );

    expect(text, contains('Help requests:'));
    expect(text, contains('arrives TRANSLATED'));
    expect(text, contains('When in doubt, it is a normal message'));
    expect(text, isNot(contains('[HELP')));
    expect(text, contains('Brazilian Portuguese'));
    expect(text, contains('help, slower'));
  });

  test('pedido para encerrar ou pausar reconhecido pela IA', () {
    final end = turnFromJson(
        {'hasError': false, 'command': 'end', 'feedback': 'Goodbye!'},
        'I want to stop now', 'Inglês');
    expect(end.command, LessonCommand.end);
    expect(end.text, isEmpty); // a despedida é do app

    final pause = turnFromJson(
        {'hasError': false, 'command': 'pause'}, 'Hold on a second', 'Inglês');
    expect(pause.command, LessonCommand.pause);

    final normal = turnFromJson(
        {'hasError': false, 'command': '', 'feedback': 'Nice!', 'question': 'Why?'},
        'I stop at the gym after work', 'Inglês');
    expect(normal.command, isNull);
  });

  test('instruções: explicação em português e comandos da aula', () {
    final text = conversationInstructions(
      const StudentProfile(
        targetLanguage: 'Inglês',
        cefrLevel: CefrLevel.a2,
        lastSessionConfig: SessionConfig(
            mode: SessionMode.continuous, speechRate: SpeechRate.normal),
      ),
      const SessionConfig(
          mode: SessionMode.continuous, speechRate: SpeechRate.normal),
    );

    // A explicação da correção só em português, sem palavras da aula.
    expect(text, contains('NO word or sentence in Inglês'));
    expect(text, contains('NO curly braces'));
    expect(text, contains('A preposição para períodos do dia está errada.'));
    expect(text, contains('command="end"'));
    expect(text, contains('command, hasError'));
  });

  test('instrução reescrita: lida da resposta', () {
    expect(rewrittenInstructionFromJson({'instruction': ' Use {in}. '}),
        'Use {in}.');
    expect(rewrittenInstructionFromJson({}), isNull);
  });

  test('resposta vazia: frase de reserva no idioma da aula', () {
    final turn = turnFromJson({'hasError': false}, 'hola', 'Espanhol');

    expect(turn.text, contains('Perdón'));
  });
}
