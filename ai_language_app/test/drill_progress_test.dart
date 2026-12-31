import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/core/services/conversation_prompt.dart';
import 'package:ai_language_app/core/storage/drill_progress_store.dart';
import 'package:ai_language_app/core/storage/key_value_store.dart';
import 'package:ai_language_app/domain/drill/drill_progress.dart';
import 'package:ai_language_app/domain/models/session_config.dart';
import 'package:ai_language_app/domain/models/student_profile.dart';
import 'package:ai_language_app/features/drill/drill_screen.dart';

class _MemoryStore implements KeyValueStore {
  final data = <String, String>{};
  @override
  Future<String?> getString(String key) async => data[key];
  @override
  Future<void> setString(String key, String value) async => data[key] = value;
  @override
  Future<void> remove(String key) async => data.remove(key);
}

void main() {
  DrillProgress play(DrillProgress p, List<bool> results) {
    for (final hit in results) {
      p = p.record(hit).progress;
    }
    return p;
  }

  test('7 de 10 na mesma rodada passam de fase', () {
    var p = const DrillProgress(stage: DrillStage.oneWord);
    p = play(p, [true, true, false, true, true, false, true, true, false]);
    expect(p.round.length, 9);
    expect(p.hits, 6);
    final end = p.record(true); // décimo: 7 acertos
    expect(end.end, (hits: 7, passed: true, advanced: true));
    expect(end.progress.stage, DrillStage.twoWords);
    expect(end.progress.round, isEmpty); // rodada nova começa do zero
  });

  test('menos de 7 de 10: outra rodada na mesma fase', () {
    var p = const DrillProgress(stage: DrillStage.twoWords);
    p = play(p, [true, false, true, false, true, false, true, false, true]);
    final end = p.record(true); // 6 acertos
    expect(end.end, (hits: 6, passed: false, advanced: false));
    expect(end.progress.stage, DrillStage.twoWords);
    expect(end.progress.round, isEmpty);
  });

  test('não dá para passar só tentando: erros contam na rodada', () {
    var p = const DrillProgress(stage: DrillStage.oneWord);
    p = play(p, [false, false, false, false]); // 4 erros
    expect(p.canStillPass, isFalse); // no máximo 6 de 10
    expect(
        const DrillProgress(stage: DrillStage.oneWord).canStillPass, isTrue);
  });

  test('na última fase, passar não muda de fase', () {
    var p = const DrillProgress(stage: DrillStage.longPhrase);
    p = play(p, List.filled(9, true));
    final end = p.record(true);
    expect(end.end, (hits: 10, passed: true, advanced: false));
    expect(end.progress.stage, DrillStage.longPhrase);
    expect(p.isLastStage, isTrue);
  });

  test('frase de erro: sorteada, nunca a mesma duas vezes seguidas', () {
    expect(missLines.length, greaterThanOrEqualTo(5));
    final picker = LinePicker(missLines, random: Random(7));
    final said = <String>[];
    for (var i = 0; i < 200; i++) {
      said.add(picker.next());
    }
    for (var i = 1; i < said.length; i++) {
      expect(said[i], isNot(said[i - 1]));
    }
    expect(said.toSet(), missLines.toSet()); // todas aparecem
  });

  test('média do fim conta todas as tentativas, inclusive as erradas', () {
    expect(averageScore([60, 100]), 80); // errou e acertou: não é 100
    expect(averageScore([100, 100, 40]), 80);
    expect(averageScore([]), 0);
  });

  test('fase inicial pelo nível', () {
    expect(startStageFor(CefrLevel.a1), DrillStage.oneWord);
    expect(startStageFor(CefrLevel.a2), DrillStage.oneWord);
    expect(startStageFor(CefrLevel.b1), DrillStage.threeWords);
    expect(startStageFor(CefrLevel.b2), DrillStage.shortPhrase);
    expect(startStageFor(CefrLevel.c1), DrillStage.mediumPhrase);
  });

  test('o progresso fica guardado por idioma, e registro ruim recomeça',
      () async {
    final memory = _MemoryStore();
    final store = DrillProgressStore(memory);
    expect((await store.load('Inglês', CefrLevel.a2)).stage,
        DrillStage.oneWord);
    await store.save(
        'Inglês',
        const DrillProgress(
            stage: DrillStage.threeWords, round: [true, false, true]));
    final back = await store.load('Inglês', CefrLevel.a2);
    expect(back.stage, DrillStage.threeWords);
    expect(back.round, isEmpty); // a rodada recomeça ao abrir
    // Outro idioma começa do zero.
    expect((await store.load('Espanhol', CefrLevel.a2)).stage,
        DrillStage.oneWord);
    memory.data['drill_progress_v1_Inglês'] = 'não é json';
    expect((await store.load('Inglês', CefrLevel.b1)).stage,
        DrillStage.threeWords); // a do nível B1
  });

  test('itens recentes: guarda só os últimos', () async {
    final store = DrillProgressStore(_MemoryStore());
    await store.saveRecent('Inglês', [for (var i = 0; i < 80; i++) 'w$i']);
    final recent = await store.loadRecent('Inglês');
    expect(recent.length, DrillProgressStore.maxRecent);
    expect(recent.last, 'w79');
  });

  test('a IA recebe a regra da fase e o que evitar', () {
    const profile = StudentProfile(
      targetLanguage: 'Inglês',
      cefrLevel: CefrLevel.a2,
      lastSessionConfig: SessionConfig(
          mode: SessionMode.continuous, speechRate: SpeechRate.normal),
    );
    const config = SessionConfig(
        mode: SessionMode.continuous, speechRate: SpeechRate.normal);
    final text = phraseDrillInstructions(profile, config, 8,
        stage: DrillStage.oneWord, avoid: ['coffee', 'water']);
    expect(text, contains('ONE single word'));
    expect(text, contains('coffee | water'));
    expect(text, contains('Exactly 8 items'));
  });

  test('sem a IA, as fases de palavras têm itens do tamanho certo', () {
    for (final stage in [
      DrillStage.oneWord,
      DrillStage.twoWords,
      DrillStage.threeWords,
    ]) {
      final items = fallbackDrillPhrases('Inglês', stage: stage);
      expect(items, isNotEmpty);
      for (final item in items) {
        expect(item.text.split(' ').length, stage.maxWords);
      }
    }
  });
}
