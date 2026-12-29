import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/core/storage/key_value_store.dart';
import 'package:ai_language_app/core/storage/progress_store.dart';

class _MemoryKv implements KeyValueStore {
  final Map<String, String> data = {};
  @override
  Future<String?> getString(String key) async => data[key];
  @override
  Future<void> setString(String key, String value) async => data[key] = value;
  @override
  Future<void> remove(String key) async => data.remove(key);
}

LessonRecord _lesson(DateTime date,
        {int seconds = 600, int answers = 10, int corrections = 2, int words = 3}) =>
    LessonRecord(
      date: date,
      seconds: seconds,
      answers: answers,
      corrections: corrections,
      words: words,
      language: 'Inglês',
    );

void main() {
  final now = DateTime(2026, 12, 20, 15);

  test('guarda e lê as aulas', () async {
    final store = ProgressStore(_MemoryKv());
    expect(await store.loadAll(), isEmpty);
    await store.record(_lesson(DateTime(2026, 12, 19, 9), seconds: 900));
    await store.record(_lesson(now));
    final all = await store.loadAll();
    expect(all.length, 2);
    expect(all.first.seconds, 900);
    expect(all.last.language, 'Inglês');
  });

  test('aula sem nenhuma fala do aluno não conta', () async {
    final store = ProgressStore(_MemoryKv());
    await store.record(_lesson(now, answers: 0));
    expect(await store.loadAll(), isEmpty);
  });

  test('números da semana somam só os últimos 7 dias', () {
    final all = [
      _lesson(DateTime(2026, 12, 20, 8), seconds: 600, words: 2),
      _lesson(DateTime(2026, 12, 18, 8), seconds: 1200, words: 4),
      _lesson(DateTime(2026, 12, 14, 8), seconds: 300, words: 1), // 6 dias: entra
      _lesson(DateTime(2026, 12, 13, 8), seconds: 6000, words: 9), // 7 dias: fora
    ];
    final s = ProgressStore.statsFor(all, now);
    expect(s.lessons, 3);
    expect(s.minutes, 35); // (600 + 1200 + 300) / 60
    expect(s.newWords, 7);
    expect(s.answers, 30);
    expect(s.hasHistory, isTrue);
  });

  test('sequência de dias: conta até hoje e quebra depois de um dia sem aula', () {
    // Hoje, ontem e anteontem: 3 dias seguidos.
    final three = [
      _lesson(DateTime(2026, 12, 20, 8)),
      _lesson(DateTime(2026, 12, 19, 8)),
      _lesson(DateTime(2026, 12, 18, 8)),
    ];
    expect(ProgressStore.statsFor(three, now).streakDays, 3);

    // Sem aula hoje ainda, mas ontem e anteontem tiveram: continua 2.
    final noToday = three.sublist(1);
    expect(ProgressStore.statsFor(noToday, now).streakDays, 2);

    // Um dia inteiro sem aula quebra a sequência.
    final broken = [
      _lesson(DateTime(2026, 12, 20, 8)),
      _lesson(DateTime(2026, 12, 18, 8)),
    ];
    expect(ProgressStore.statsFor(broken, now).streakDays, 1);

    // Várias aulas no mesmo dia contam um dia só.
    final sameDay = [
      _lesson(DateTime(2026, 12, 20, 8)),
      _lesson(DateTime(2026, 12, 20, 18)),
    ];
    expect(ProgressStore.statsFor(sameDay, now).streakDays, 1);

    // Última aula há 3 dias: sem sequência.
    final old = [_lesson(DateTime(2026, 12, 17, 8))];
    expect(ProgressStore.statsFor(old, now).streakDays, 0);
  });

  test('sem histórico: tudo zero', () {
    final s = ProgressStore.statsFor([], now);
    expect(s.hasHistory, isFalse);
    expect(s.lessons, 0);
    expect(s.streakDays, 0);
  });

  test('dado corrompido não quebra: volta vazio', () async {
    final kv = _MemoryKv()..data['progress_v1'] = 'isto não é json';
    expect(await ProgressStore(kv).loadAll(), isEmpty);
    kv.data['progress_v1'] = '[1, "x", {"date": "ruim"}, {"date": "2026-12-19T09:00:00.000"}]';
    final all = await ProgressStore(kv).loadAll();
    expect(all.length, 1); // só o registro válido sobrevive
  });

  test('guarda só as últimas aulas', () async {
    final store = ProgressStore(_MemoryKv());
    for (var i = 0; i < ProgressStore.maxRecords + 5; i++) {
      await store.record(_lesson(DateTime(2026, 1, 1).add(Duration(days: i)), seconds: i + 1));
    }
    final all = await store.loadAll();
    expect(all.length, ProgressStore.maxRecords);
    expect(all.last.seconds, ProgressStore.maxRecords + 5);
  });
}
