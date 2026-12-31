import 'dart:convert';

import '../../domain/drill/drill_progress.dart';
import '../../domain/models/student_profile.dart';
import 'key_value_store.dart';

/// Guarda o progresso do exercício "Repetir frases", um por idioma, e os
/// itens praticados por último (para a IA não repetir sempre os mesmos).
class DrillProgressStore {
  DrillProgressStore(this._store);
  final KeyValueStore _store;

  static const maxRecent = 60;

  String _key(String language) => 'drill_progress_v1_$language';
  String _recentKey(String language) => 'drill_recent_v1_$language';

  /// O progresso do idioma; na primeira vez, a fase do nível do aluno.
  Future<DrillProgress> load(String language, CefrLevel level) async {
    try {
      final raw = await _store.getString(_key(language));
      if (raw != null) {
        final progress = DrillProgress.fromJson(jsonDecode(raw));
        if (progress != null) return progress;
      }
    } catch (_) {}
    return DrillProgress(stage: startStageFor(level));
  }

  Future<void> save(String language, DrillProgress progress) async {
    try {
      await _store.setString(_key(language), jsonEncode(progress.toJson()));
    } catch (_) {}
  }

  /// Os itens praticados por último (o mais recente no fim).
  Future<List<String>> loadRecent(String language) async {
    try {
      final raw = await _store.getString(_recentKey(language));
      if (raw == null) return [];
      final list = jsonDecode(raw);
      if (list is! List) return [];
      return [for (final item in list) if (item is String) item];
    } catch (_) {
      return [];
    }
  }

  Future<void> saveRecent(String language, List<String> items) async {
    final kept = items.length > maxRecent
        ? items.sublist(items.length - maxRecent)
        : items;
    try {
      await _store.setString(_recentKey(language), jsonEncode(kept));
    } catch (_) {}
  }
}

final drillProgressStore = DrillProgressStore(SharedPrefsStore());
