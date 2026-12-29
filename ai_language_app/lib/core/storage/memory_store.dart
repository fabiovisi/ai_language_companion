import 'dart:convert';

import 'key_value_store.dart';

/// Memória do aluno, uma por idioma: um resumo curto (em português) com fatos
/// pessoais, interesses e erros que se repetem. Fica guardada no aparelho e
/// vai nas instruções da IA a cada aula.
class MemoryStore {
  MemoryStore(this._store);

  final KeyValueStore _store;

  static String _key(String language) => 'memory_v1_$language';

  /// Memória do idioma, ou null se não houver (ou se o dado estiver ruim).
  Future<String?> load(String language) async {
    try {
      final raw = await _store.getString(_key(language));
      if (raw == null) return null;
      final memory = (jsonDecode(raw) as Map<String, dynamic>)['memory'];
      return memory is String && memory.trim().isNotEmpty ? memory : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> save(String language, String memory) async {
    try {
      await _store.setString(
        _key(language),
        jsonEncode({
          'memory': memory,
          'updatedAt': DateTime.now().toIso8601String(),
        }),
      );
    } catch (_) {
      // Sem armazenamento, a memória vale só até fechar o app.
    }
  }

  /// Apaga a memória e a nota da última aula do idioma.
  Future<void> clear(String language) async {
    try {
      await _store.remove(_key(language));
      await _store.remove(_lessonKey(language));
      await _store.remove(_reviewKey(language));
    } catch (_) {}
  }

  // — Nota da última aula: o assunto, para retomar na próxima —

  static String _lessonKey(String language) => 'last_lesson_v1_$language';

  /// Nota e data da última aula do idioma, ou null se não houver.
  Future<({String note, DateTime date})?> loadLastLesson(
      String language) async {
    try {
      final raw = await _store.getString(_lessonKey(language));
      if (raw == null) return null;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final note = data['note'];
      final date = DateTime.tryParse('${data['date']}');
      if (note is! String || note.trim().isEmpty || date == null) return null;
      return (note: note, date: date);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveLastLesson(String language, String note,
      {DateTime? date}) async {
    try {
      await _store.setString(
        _lessonKey(language),
        jsonEncode({
          'note': note,
          'date': (date ?? DateTime.now()).toIso8601String(),
        }),
      );
    } catch (_) {}
  }

  // — Frases para revisar: as correções da última aula, para o aquecimento —
  static String _reviewKey(String language) => 'review_v1_$language';

  /// Quanto tempo as frases para revisar continuam valendo.
  static const reviewMaxAge = Duration(days: 14);

  /// Guarda as frases (formas corretas) que o aluno errou na última aula.
  /// Lista vazia apaga as anteriores: ele foi bem e não há o que revisar.
  Future<void> saveReviewItems(String language, List<String> items,
      {DateTime? date}) async {
    try {
      if (items.isEmpty) {
        await _store.remove(_reviewKey(language));
        return;
      }
      await _store.setString(
        _reviewKey(language),
        jsonEncode({
          'items': items,
          'date': (date ?? DateTime.now()).toIso8601String(),
        }),
      );
    } catch (_) {}
  }

  /// Frases para revisar do idioma, ou lista vazia se não houver, se forem
  /// antigas demais ou se o dado estiver ruim.
  Future<List<String>> loadReviewItems(String language, {DateTime? now}) async {
    try {
      final raw = await _store.getString(_reviewKey(language));
      if (raw == null) return [];
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final date = DateTime.tryParse('${data['date']}');
      final items = data['items'];
      if (date == null || items is! List) return [];
      final today = now ?? DateTime.now();
      if (today.difference(date) > reviewMaxAge) return [];
      return [
        for (final item in items)
          if (item is String && item.trim().isNotEmpty) item.trim(),
      ];
    } catch (_) {
      return [];
    }
  }
}

/// Instância usada pelo app.
final studentMemory = MemoryStore(SharedPrefsStore());
