import 'dart:async';
import 'dart:io' show File;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Sons curtos que avisam a mudança de estado sem olhar a tela.
enum Cue {
  /// Dois tons subindo: o microfone abriu, pode falar.
  listen([(660.0, 90), (880.0, 130)]),

  /// Dois tons descendo: o microfone fechou, a IA recebeu a fala.
  heard([(660.0, 80), (440.0, 120)]);

  /// Notas: frequência (Hz) e duração (ms).
  final List<(double, int)> notes;
  const Cue(this.notes);
}

const _sampleRate = 22050;

/// Gera um arquivo WAV (16 bits, mono) com as notas em sequência. Cada nota
/// tem entrada e saída suaves, para não estalar.
Uint8List buildCueWav(List<(double, int)> notes, {double volume = 0.35}) {
  final samples = <int>[];
  for (final (freq, ms) in notes) {
    final count = _sampleRate * ms ~/ 1000;
    final fade = math.min(count ~/ 2, _sampleRate * 8 ~/ 1000);
    for (var i = 0; i < count; i++) {
      var gain = volume;
      if (i < fade) gain *= i / fade;
      if (count - i < fade) gain *= (count - i) / fade;
      final value = math.sin(2 * math.pi * freq * i / _sampleRate) * gain;
      samples.add((value * 32767).round());
    }
  }
  final dataLength = samples.length * 2;
  final bytes = ByteData(44 + dataLength);
  void text(int offset, String s) {
    for (var i = 0; i < s.length; i++) {
      bytes.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  bytes.setUint32(4, 36 + dataLength, Endian.little);
  text(8, 'WAVE');
  text(12, 'fmt ');
  bytes.setUint32(16, 16, Endian.little);
  bytes.setUint16(20, 1, Endian.little); // PCM
  bytes.setUint16(22, 1, Endian.little); // mono
  bytes.setUint32(24, _sampleRate, Endian.little);
  bytes.setUint32(28, _sampleRate * 2, Endian.little);
  bytes.setUint16(32, 2, Endian.little);
  bytes.setUint16(34, 16, Endian.little);
  text(36, 'data');
  bytes.setUint32(40, dataLength, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    bytes.setInt16(44 + i * 2, samples[i], Endian.little);
  }
  return bytes.buffer.asUint8List();
}

/// Toca os avisos sonoros. Nunca lança erro: sem som, a aula segue normal.
class CuePlayer {
  AudioPlayer? _player;
  final _files = <Cue, String>{};

  /// Liga ou desliga os avisos.
  bool enabled = true;

  /// Toca o aviso e espera terminar, para que o microfone não o grave.
  Future<void> play(Cue cue) async {
    if (!enabled) return;
    try {
      final player = _player ??= AudioPlayer()
        ..eventStream.listen((_) {}, onError: (Object _) {});
      final done = Completer<void>();
      final sub = player.onPlayerComplete.listen((_) {
        if (!done.isCompleted) done.complete();
      });
      try {
        await player.play(await _source(cue));
        final total = cue.notes.fold<int>(0, (sum, n) => sum + n.$2);
        await done.future.timeout(Duration(milliseconds: total + 600),
            onTimeout: () {});
      } finally {
        await sub.cancel();
      }
    } catch (_) {}
  }

  Future<Source> _source(Cue cue) async {
    final wav = buildCueWav(cue.notes);
    if (kIsWeb) return BytesSource(wav, mimeType: 'audio/wav');
    var path = _files[cue];
    if (path == null) {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/prosa_cue_${cue.name}.wav');
      await file.writeAsBytes(wav, flush: true);
      path = _files[cue] = file.path;
    }
    return DeviceFileSource(path, mimeType: 'audio/wav');
  }

  Future<void> dispose() async {
    try {
      await _player?.dispose();
    } catch (_) {}
    _player = null;
  }
}
