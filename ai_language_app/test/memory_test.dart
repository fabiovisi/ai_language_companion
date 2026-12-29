import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/core/services/conversation_prompt.dart';
import 'package:ai_language_app/core/storage/key_value_store.dart';
import 'package:ai_language_app/core/storage/memory_store.dart';
import 'package:ai_language_app/domain/models/session_config.dart';
import 'package:ai_language_app/domain/models/student_profile.dart';

/// Armazenamento em memória, só para os testes.
class _MemoryKv implements KeyValueStore {
  final data = <String, String>{};

  @override
  Future<String?> getString(String key) async => data[key];

  @override
  Future<void> setString(String key, String value) async => data[key] = value;

  @override
  Future<void> remove(String key) async => data.remove(key);
}

const _profile = StudentProfile(
  targetLanguage: 'Inglês',
  cefrLevel: CefrLevel.a2,
  lastSessionConfig:
      SessionConfig(mode: SessionMode.continuous, speechRate: SpeechRate.normal),
);
const _config =
    SessionConfig(mode: SessionMode.continuous, speechRate: SpeechRate.normal);

void main() {
  group('MemoryStore', () {
    test('guarda e recupera por idioma', () async {
      final kv = _MemoryKv();
      final store = MemoryStore(kv);
      await store.save('Inglês', '- Trabalha como desenvolvedor');

      expect(await store.load('Inglês'), '- Trabalha como desenvolvedor');
      expect(await store.load('Espanhol'), isNull);
    });

    test('apagar remove só o idioma', () async {
      final store = MemoryStore(_MemoryKv());
      await store.save('Inglês', '- Gosta de surfar');
      await store.save('Espanhol', '- Mora em Brasília');
      await store.clear('Inglês');

      expect(await store.load('Inglês'), isNull);
      expect(await store.load('Espanhol'), '- Mora em Brasília');
    });

    test('dado corrompido não quebra', () async {
      final kv = _MemoryKv()..data['memory_v1_Inglês'] = '{ruim';

      expect(await MemoryStore(kv).load('Inglês'), isNull);
    });
  });

  group('frases para revisar (aquecimento)', () {
    final now = DateTime(2026, 12, 20, 10);

    test('guarda e lê as frases da última aula', () async {
      final store = MemoryStore(_MemoryKv());
      expect(await store.loadReviewItems('Inglês', now: now), isEmpty);
      await store.saveReviewItems(
          'Inglês', ['I went to the park.', 'She has two brothers.'],
          date: DateTime(2026, 12, 19));
      expect(await store.loadReviewItems('Inglês', now: now),
          ['I went to the park.', 'She has two brothers.']);
      // Cada idioma tem as suas.
      expect(await store.loadReviewItems('Espanhol', now: now), isEmpty);
    });

    test('frases com mais de 14 dias não valem mais', () async {
      final store = MemoryStore(_MemoryKv());
      await store.saveReviewItems('Inglês', ['I went.'],
          date: DateTime(2026, 12, 5)); // 15 dias antes
      expect(await store.loadReviewItems('Inglês', now: now), isEmpty);
      await store.saveReviewItems('Inglês', ['I went.'],
          date: DateTime(2026, 12, 7)); // 13 dias antes
      expect(await store.loadReviewItems('Inglês', now: now), ['I went.']);
    });

    test('lista vazia apaga as frases anteriores', () async {
      final store = MemoryStore(_MemoryKv());
      await store.saveReviewItems('Inglês', ['I went.'], date: now);
      await store.saveReviewItems('Inglês', const []);
      expect(await store.loadReviewItems('Inglês', now: now), isEmpty);
    });

    test('apagar a memória também apaga as frases para revisar', () async {
      final store = MemoryStore(_MemoryKv());
      await store.saveReviewItems('Inglês', ['I went.'], date: now);
      await store.clear('Inglês');
      expect(await store.loadReviewItems('Inglês', now: now), isEmpty);
    });

    test('dado corrompido não quebra', () async {
      final kv = _MemoryKv()..data['review_v1_Inglês'] = 'não é json';
      expect(await MemoryStore(kv).loadReviewItems('Inglês', now: now), isEmpty);
    });
  });

  group('instruções', () {
    test('com memória: entra nas instruções da aula', () {
      final text = conversationInstructions(_profile, _config,
          memory: '- Gosta de surfar\n- Erra o passado de "go"');

      expect(text, contains('What you remember about the student'));
      expect(text, contains('- Gosta de surfar'));
    });

    test('sem memória: nenhum bloco', () {
      expect(conversationInstructions(_profile, _config),
          isNot(contains('What you remember')));
      expect(conversationInstructions(_profile, _config, memory: '  '),
          isNot(contains('What you remember')));
    });

    test('o que já foi conversado na aula entra nas instruções', () {
      final text = conversationInstructions(_profile, _config,
          lessonSoFar: '- You asked: Do you surf? / Student: Yes, every day.');
      expect(text, contains('Already talked about in THIS lesson'));
      expect(text, contains('Student: Yes, every day.'));
      expect(conversationInstructions(_profile, _config),
          isNot(contains('Already talked about')));
      // Regras para a conversa avançar e ser divertida.
      expect(text, contains('after 2 or 3 questions about the same point'));
      expect(text, contains('fun fact'));
    });

    test('registro da aula: pergunta da IA e resposta do aluno', () {
      final log = LessonLog();
      // Abertura: a primeira pergunta ainda não tem resposta.
      log.record('', {'feedback': 'Hi!', 'question': 'Do you like surfing?'});
      expect(log.promptText, isNull);

      log.record('Yes, I love it.',
          {'feedback': 'Cool!', 'question': 'Morning or afternoon?'});
      // Com erro: a resposta vem na nova tentativa, à mesma pergunta.
      log.record('In morning.', {'hasError': true, 'reaction': 'Oh!'});
      // Ajuda: não é resposta, e a pergunta continua a mesma.
      log.record("I don't understand.",
          {'help': 'Manhã ou tarde.', 'question': 'Morning or evening?'});
      log.record('In the morning.',
          {'feedback': 'Nice!', 'question': 'Where did you learn?'});
      // Comando: não entra.
      log.record('Pause.', {'command': 'pause'});

      expect(log.items, [
        (question: 'Do you like surfing?', answer: 'Yes, I love it.'),
        (question: 'Morning or afternoon?', answer: 'In the morning.'),
      ]);
      expect(log.promptText,
          contains('- You asked: Morning or afternoon? / Student: In the morning.'));
    });

    test('registro da aula guarda só as últimas trocas', () {
      final log = LessonLog(maxItems: 2);
      log.record('', {'question': 'Q1'});
      for (final n in [1, 2, 3]) {
        log.record('A$n', {'question': 'Q${n + 1}'});
      }
      expect(log.items.map((i) => i.answer), ['A2', 'A3']);
    });

    test('pedido de atualização leva a memória anterior e as trocas', () {
      final message = memoryUpdateMessage('- Mora em Brasília', [
        (user: 'I surf every weekend', model: '{"feedback": "Cool!"}'),
      ]);

      expect(message, contains('- Mora em Brasília'));
      expect(message, contains('Student: I surf every weekend'));
      expect(memoryUpdateMessage(null, const []), contains('(empty)'));
    });

    test('memória atualizada: lida e limitada em tamanho', () {
      final r = memoryFromJson({
        'memory': ' - Gosta de surfar ',
        'lessonNote': ' Contou que vai a Lisboa. ',
      });
      expect(r?.memory, '- Gosta de surfar');
      expect(r?.lessonNote, 'Contou que vai a Lisboa.');
      expect(memoryFromJson({'memory': ''}), isNull);
      expect(memoryFromJson({}), isNull);
      expect(memoryFromJson({'memory': 'x' * 2000})!.memory.length, 800);
      expect(memoryFromJson({'memory': 'a', 'lessonNote': 'y' * 900})!
          .lessonNote!
          .length, 300);
      expect(memoryFromJson({'memory': 'a'})!.lessonNote, isNull);
    });

    test('pedido de atualização leva a nota desta aula', () {
      expect(memoryUpdateMessage(null, const [], lessonNote: 'Falou de surfe.'),
          contains('Falou de surfe.'));
    });
  });

  group('retomar a aula anterior', () {
    final now = DateTime(2026, 11, 27, 9);

    test('texto conforme os dias', () {
      expect(previousLessonText('Falou de Lisboa.', DateTime(2026, 11, 27, 7),
              now: now),
          'earlier today: Falou de Lisboa.');
      expect(previousLessonText('X', DateTime(2026, 11, 26, 22), now: now),
          'yesterday: X');
      expect(previousLessonText('X', DateTime(2026, 11, 20), now: now),
          '7 days ago: X');
    });

    test('assunto antigo, vazio ou sem data: não retoma', () {
      expect(previousLessonText('X', DateTime(2026, 11, 1), now: now), isNull);
      expect(previousLessonText('', DateTime(2026, 11, 26), now: now), isNull);
      expect(previousLessonText('X', null, now: now), isNull);
    });

    test('abertura leva a aula anterior quando houver', () {
      const config = SessionConfig(
          mode: SessionMode.continuous, speechRate: SpeechRate.normal);
      expect(openingMessage(config, previousLesson: 'yesterday: Falou de Lisboa.'),
          contains('Previous lesson (yesterday: Falou de Lisboa.)'));
      expect(openingMessage(config), isNot(contains('Previous lesson')));
    });

    test('nota da última aula: guarda, lê e apaga junto com a memória',
        () async {
      final store = MemoryStore(_MemoryKv());
      await store.save('Inglês', '- Gosta de surfar');
      await store.saveLastLesson('Inglês', 'Falou de Lisboa.',
          date: DateTime(2026, 11, 26));

      final last = await store.loadLastLesson('Inglês');
      expect(last?.note, 'Falou de Lisboa.');
      expect(last?.date, DateTime(2026, 11, 26));
      expect(await store.loadLastLesson('Espanhol'), isNull);

      await store.clear('Inglês');
      expect(await store.loadLastLesson('Inglês'), isNull);
    });
  });
}
