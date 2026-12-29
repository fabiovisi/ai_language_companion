import 'dart:convert';

import 'key_value_store.dart';

/// O que aconteceu numa aula, guardado para mostrar o progresso.
class LessonRecord {
  final DateTime date; // quando terminou
  final int seconds; // tempo de aula, sem as pausas
  final int answers; // quantas vezes o aluno falou
  final int corrections; // frases corrigidas
  final int words; // palavras novas explicadas
  final String language;

  const LessonRecord({
    required this.date,
    required this.seconds,
    required this.answers,
    required this.corrections,
    required this.words,
    required this.language,
  });

  Map<String, dynamic> toJson() => {
        'date': date.toIso8601String(),
        's': seconds,
        'a': answers,
        'c': corrections,
        'w': words,
        'l': language,
      };

  /// Null se o registro estiver ruim (ignorado, sem derrubar os outros).
  static LessonRecord? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final date = DateTime.tryParse('${json['date']}');
    int n(Object? v) => v is int && v >= 0 ? v : 0;
    if (date == null) return null;
    return LessonRecord(
      date: date,
      seconds: n(json['s']),
      answers: n(json['a']),
      corrections: n(json['c']),
      words: n(json['w']),
      language: json['l'] is String ? json['l'] as String : '',
    );
  }
}

/// Números da última semana (e a sequência de dias) para a tela inicial.
class ProgressStats {
  final int minutes;
  final int lessons;
  final int answers;
  final int corrections;
  final int newWords;

  /// Dias seguidos com aula, contando até hoje (ou até ontem, se hoje ainda
  /// não teve aula: a sequência só quebra depois de um dia inteiro sem aula).
  final int streakDays;

  /// Tem alguma aula guardada (de qualquer data)?
  final bool hasHistory;

  const ProgressStats({
    this.minutes = 0,
    this.lessons = 0,
    this.answers = 0,
    this.corrections = 0,
    this.newWords = 0,
    this.streakDays = 0,
    this.hasHistory = false,
  });
}

/// Histórico de aulas no aparelho. Guarda as últimas [maxRecords].
class ProgressStore {
  ProgressStore(this._store);
  final KeyValueStore _store;

  static const _key = 'progress_v1';
  static const maxRecords = 400;

  Future<List<LessonRecord>> loadAll() async {
    try {
      final raw = await _store.getString(_key);
      if (raw == null) return [];
      final list = jsonDecode(raw);
      if (list is! List) return [];
      final records = <LessonRecord>[];
      for (final item in list) {
        final record = LessonRecord.fromJson(item);
        if (record != null) records.add(record);
      }
      return records;
    } catch (_) {
      return [];
    }
  }

  /// Guarda uma aula. Aulas sem nenhuma fala do aluno não contam.
  Future<void> record(LessonRecord lesson) async {
    if (lesson.answers <= 0) return;
    try {
      final all = await loadAll()
        ..add(lesson);
      final kept = all.length > maxRecords
          ? all.sublist(all.length - maxRecords)
          : all;
      await _store.setString(_key, jsonEncode([for (final r in kept) r.toJson()]));
    } catch (_) {
      // Sem armazenamento, o progresso vale só até fechar o app.
    }
  }

  Future<void> clear() async {
    try {
      await _store.remove(_key);
    } catch (_) {}
  }

  /// Números dos últimos 7 dias (hoje e os 6 anteriores) e a sequência.
  static ProgressStats statsFor(List<LessonRecord> all, DateTime now) {
    DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
    final today = day(now);
    final weekStart = today.subtract(const Duration(days: 6));

    var seconds = 0, lessons = 0, answers = 0, corrections = 0, words = 0;
    final days = <DateTime>{};
    for (final r in all) {
      final d = day(r.date);
      days.add(d);
      if (d.isBefore(weekStart) || d.isAfter(today)) continue;
      seconds += r.seconds;
      lessons++;
      answers += r.answers;
      corrections += r.corrections;
      words += r.words;
    }

    // Sequência: dias seguidos terminando hoje, ou ontem se hoje não teve.
    var streak = 0;
    var cursor = days.contains(today)
        ? today
        : today.subtract(const Duration(days: 1));
    while (days.contains(cursor)) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }

    return ProgressStats(
      minutes: (seconds / 60).round(),
      lessons: lessons,
      answers: answers,
      corrections: corrections,
      newWords: words,
      streakDays: streak,
      hasHistory: all.isNotEmpty,
    );
  }
}

/// O histórico do app, guardado com o shared_preferences.
final progressStore = ProgressStore(SharedPrefsStore());
