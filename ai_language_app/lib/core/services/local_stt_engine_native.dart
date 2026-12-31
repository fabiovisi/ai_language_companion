import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'local_stt_models.dart';

/// Resultado de um reconhecimento no aparelho.
typedef LocalSttResult = ({
  String text,
  Duration took, // tempo só da decodificação
  Duration loaded, // tempo para carregar o modelo (0 se já estava carregado)
});

/// Reconhece a fala no próprio aparelho (sherpa-onnx), numa thread separada.
/// Os modelos ficam carregados na memória depois do primeiro uso.
class LocalSttEngine {
  LocalSttEngine._(this.modelsDir);

  /// Pasta dos modelos. No Android:
  /// `/sdcard/Android/data/com.example.ai_language_app/files/stt_models`
  final String modelsDir;

  Future<SendPort>? _worker;
  static Future<LocalSttEngine?>? _shared;

  static Future<LocalSttEngine?> create() => _shared ??= _create();

  static Future<LocalSttEngine?> _create() async {
    try {
      final base =
          (Platform.isAndroid ? await getExternalStorageDirectory() : null) ??
              await getApplicationDocumentsDirectory();
      final dir = Directory('${base.path}/stt_models');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      return LocalSttEngine._(dir.path);
    } catch (_) {
      return null;
    }
  }

  String _folder(LocalSttModel model) => '$modelsDir/${model.folder}';

  bool hasModel(LocalSttModel model) {
    final dir = Directory(_folder(model));
    if (!dir.existsSync()) return false;
    final names = [for (final f in dir.listSync()) f.uri.pathSegments.last];
    return pickTokensFile(names) != null &&
        pickModelFile(names, 'encoder') != null;
  }

  /// Baixa os arquivos do modelo, um a um, para uma pasta temporária, e só
  /// no fim a põe no lugar: em caso de erro, não deixa nada pela metade.
  /// [onProgress]: 0.0 a 1.0 do total.
  Future<void> download(LocalSttModel model,
      {void Function(double progress)? onProgress}) async {
    final base = model.downloadBase;
    if (base == null || model.files.isEmpty) {
      throw Exception('este modelo não tem download pelo app');
    }
    final temp = Directory('$modelsDir/.tmp-${model.folder}');
    if (temp.existsSync()) temp.deleteSync(recursive: true);
    temp.createSync(recursive: true);
    try {
      final total = model.sizeMb * 1024 * 1024;
      var received = 0;
      final client = http.Client();
      try {
        for (final name in model.files) {
          final response =
              await client.send(http.Request('GET', Uri.parse('$base/$name')));
          if (response.statusCode != 200) {
            throw Exception('download falhou (HTTP ${response.statusCode}): $name');
          }
          final sink = File('${temp.path}/$name').openWrite();
          var fileBytes = 0;
          try {
            await for (final chunk in response.stream
                .timeout(const Duration(seconds: 60))) {
              sink.add(chunk);
              fileBytes += chunk.length;
              received += chunk.length;
              onProgress?.call((received / total).clamp(0.0, 1.0));
            }
          } finally {
            await sink.close();
          }
          final expected = response.contentLength;
          if (expected != null && fileBytes != expected) {
            throw Exception('arquivo incompleto: $name');
          }
        }
      } finally {
        client.close();
      }
      final target = Directory(_folder(model));
      if (target.existsSync()) target.deleteSync(recursive: true);
      temp.renameSync(target.path);
    } catch (_) {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
      rethrow;
    }
  }

  /// Apaga o modelo do aparelho.
  Future<void> delete(LocalSttModel model) async {
    final dir = Directory(_folder(model));
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }

  /// Carrega o modelo na memória antes da primeira fala: o carregamento leva
  /// alguns segundos e deixava a primeira resposta do aluno demorada.
  Future<void> warmUp(LocalSttModel model) async {
    if (!hasModel(model)) return;
    try {
      await recognize(model, Uint8List(16000)); // meio segundo de silêncio
    } catch (_) {}
  }

  /// [pcm16]: áudio mono de 16 kHz, 16 bits (o mesmo que o Whisper recebe).
  Future<LocalSttResult> recognize(LocalSttModel model, Uint8List pcm16) async {
    final worker = await (_worker ??= _startWorker());
    final reply = ReceivePort();
    worker.send([
      _folder(model),
      model.kind.index,
      TransferableTypedData.fromList([pcm16]),
      reply.sendPort,
    ]);
    final answer = await reply.first as List;
    reply.close();
    final error = answer[3] as String?;
    if (error != null) throw Exception(error);
    return (
      text: answer[0] as String,
      took: Duration(microseconds: answer[1] as int),
      loaded: Duration(microseconds: answer[2] as int),
    );
  }

  Future<SendPort> _startWorker() async {
    final ready = ReceivePort();
    await Isolate.spawn(_workerMain, ready.sendPort);
    final first = await ready.first;
    ready.close();
    if (first is SendPort) return first;
    _worker = null;
    throw Exception('reconhecimento local não iniciou: $first');
  }
}

// Thread do reconhecimento: carrega cada modelo uma vez e decodifica o áudio.
void _workerMain(SendPort ready) {
  try {
    sherpa.initBindings();
  } catch (e) {
    ready.send('$e');
    return;
  }
  final inbox = ReceivePort();
  ready.send(inbox.sendPort);
  final loaded = <String, sherpa.OfflineRecognizer>{};

  sherpa.OfflineRecognizer load(String folder, LocalSttKind kind) {
    final names = [
      for (final f in Directory(folder).listSync()) f.uri.pathSegments.last,
    ];
    String path(String? name) {
      if (name == null) throw Exception('arquivo do modelo não encontrado');
      return '$folder/$name';
    }

    final tokens = path(pickTokensFile(names));
    final model = switch (kind) {
      LocalSttKind.whisper => sherpa.OfflineModelConfig(
          whisper: sherpa.OfflineWhisperModelConfig(
            encoder: path(pickModelFile(names, 'encoder')),
            decoder: path(pickModelFile(names, 'decoder')),
            language: 'en',
            task: 'transcribe',
          ),
          tokens: tokens,
          numThreads: 4,
          debug: false,
        ),
      LocalSttKind.transducer => sherpa.OfflineModelConfig(
          transducer: sherpa.OfflineTransducerModelConfig(
            encoder: path(pickModelFile(names, 'encoder')),
            decoder: path(pickModelFile(names, 'decoder')),
            joiner: path(pickModelFile(names, 'joiner')),
          ),
          tokens: tokens,
          numThreads: 4,
          debug: false,
          modelType: 'nemo_transducer',
        ),
    };
    return sherpa.OfflineRecognizer(sherpa.OfflineRecognizerConfig(model: model));
  }

  inbox.listen((message) {
    final m = message as List;
    final folder = m[0] as String;
    final kind = LocalSttKind.values[m[1] as int];
    final pcm = (m[2] as TransferableTypedData).materialize().asUint8List();
    final reply = m[3] as SendPort;
    try {
      final loadWatch = Stopwatch()..start();
      var firstLoad = false;
      final recognizer = loaded.putIfAbsent(folder, () {
        firstLoad = true;
        return load(folder, kind);
      });
      final loadedIn = firstLoad ? loadWatch.elapsed : Duration.zero;

      final samples = Float32List(pcm.length ~/ 2);
      final data = ByteData.sublistView(pcm);
      for (var i = 0; i < samples.length; i++) {
        samples[i] = data.getInt16(i * 2, Endian.little) / 32768.0;
      }
      final watch = Stopwatch()..start();
      final stream = recognizer.createStream();
      stream.acceptWaveform(samples: samples, sampleRate: 16000);
      recognizer.decode(stream);
      final text = recognizer.getResult(stream).text.trim();
      stream.free();
      reply.send([text, watch.elapsedMicroseconds, loadedIn.inMicroseconds, null]);
    } catch (e) {
      reply.send(['', 0, 0, '$e']);
    }
  });
}
