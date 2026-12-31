import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart' show extractFileToDisk;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'neural_voices.dart';
import 'voice_level.dart';

/// Áudio gerado: WAV pronto para tocar, duração e tempo que levou para gerar.
/// [path]: arquivo WAV temporário (o Android não toca o áudio direto da
/// memória: "Failed to set source").
typedef GeneratedSpeech = ({
  String path,
  Duration length,
  Duration took,
  List<double> envelope, // volume a cada envelopeHop, para o círculo pulsar
});

/// Gera a fala com as vozes neurais (sherpa-onnx), numa thread separada
/// (isolate) para a tela não travar enquanto a voz é gerada. Os modelos
/// ficam carregados na memória depois do primeiro uso.
class NeuralTtsEngine {
  NeuralTtsEngine._(this.voicesDir);

  /// Pasta das vozes no aparelho. No Android:
  /// `/sdcard/Android/data/com.example.ai_language_app/files/voices`
  final String voicesDir;
  Future<SendPort>? _worker;
  int _fileIndex = 0;

  // Uma só instância no app (aula e Configurações usam a mesma).
  static Future<NeuralTtsEngine?>? _shared;
  static Future<NeuralTtsEngine?> create() => _shared ??= _create();

  static Future<NeuralTtsEngine?> _create() async {
    try {
      final base = (Platform.isAndroid ? await getExternalStorageDirectory() : null) ??
          await getApplicationDocumentsDirectory();
      final dir = Directory('${base.path}/voices');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      return NeuralTtsEngine._(dir.path);
    } catch (_) {
      return null;
    }
  }

  String _folder(NeuralVoice voice) => '$voicesDir/${voice.folder}';

  bool hasVoice(NeuralVoice voice) =>
      File('${_folder(voice)}/${voice.modelFile}').existsSync() &&
      File('${_folder(voice)}/tokens.txt').existsSync();

  // Arquivo com a versão do pacote instalado (escrito ao baixar).
  File _versionFile(NeuralVoice voice) =>
      File('${_folder(voice)}/.prosa_version');

  /// Faltando, desatualizada ou em dia. Pacote sem o arquivo de versão (baixado
  /// antes de existir o controle) vale como versão 1.
  VoiceStatus statusOf(NeuralVoice voice) {
    if (!hasVoice(voice)) return VoiceStatus.missing;
    var installed = 1;
    try {
      final file = _versionFile(voice);
      if (file.existsSync()) {
        installed = int.tryParse(file.readAsStringSync().trim()) ?? 1;
      }
    } catch (_) {}
    return installed < voice.version ? VoiceStatus.outdated : VoiceStatus.ok;
  }

  Future<GeneratedSpeech> synthesize(
      NeuralVoice voice, String text, double speed) async {
    final worker = await (_worker ??= _startWorker());
    final reply = ReceivePort();
    final watch = Stopwatch()..start();
    worker.send([_folder(voice), voice.modelFile, text, speed, reply.sendPort]);
    final answer = await reply.first as List;
    reply.close();
    final error = answer[2] as String?;
    if (error != null) throw Exception(error);
    final generated =
        (answer[0] as TransferableTypedData).materialize().asFloat32List();
    final sampleRate = answer[1] as int;
    if (generated.isEmpty || sampleRate <= 0) {
      throw Exception('a voz não gerou áudio');
    }
    // Silêncio no fim: sem ele, o tocador corta o último som de falas curtas
    // (em "O certo é", o "é" sumia).
    final samples = withTrailingSilence(generated, sampleRate);
    // Alterna entre poucos arquivos: um toca enquanto o seguinte é gerado.
    final file = File('${(await getTemporaryDirectory()).path}/'
        'speech_${_fileIndex++ % 4}.wav');
    await file.writeAsBytes(wavFromFloat32(samples, sampleRate), flush: true);
    return (
      path: file.path,
      length: Duration(
          microseconds: samples.length * 1000000 ~/ (sampleRate == 0 ? 1 : sampleRate)),
      took: watch.elapsed,
      envelope: speechEnvelope(samples, sampleRate),
    );
  }

  /// Baixa e instala o pacote da voz. [onProgress]: 0.0 a 1.0 do download;
  /// [onInstalling]: download terminado, extraindo os arquivos.
  /// Em caso de erro, não deixa nada pela metade.
  Future<void> download(NeuralVoice voice,
      {void Function(double progress)? onProgress,
      void Function()? onInstalling}) async {
    final temp = Directory('$voicesDir/.tmp-${voice.folder}');
    if (temp.existsSync()) temp.deleteSync(recursive: true);
    temp.createSync(recursive: true);
    try {
      final package = File('${temp.path}/${voice.folder}.tar.bz2');
      final client = http.Client();
      try {
        final response =
            await client.send(http.Request('GET', voice.downloadUrl));
        if (response.statusCode != 200) {
          throw Exception('download falhou (HTTP ${response.statusCode})');
        }
        final total = response.contentLength ?? voice.sizeMb * 1024 * 1024;
        final sink = package.openWrite();
        var received = 0;
        await for (final chunk in response.stream) {
          sink.add(chunk);
          received += chunk.length;
          onProgress?.call((received / total).clamp(0.0, 1.0));
        }
        await sink.close();
      } finally {
        client.close();
      }

      onInstalling?.call();
      final packagePath = package.path;
      final outPath = '${temp.path}/out';
      // Extrair demora: numa thread separada, para a tela não travar.
      await Isolate.run(() => extractFileToDisk(packagePath, outPath));
      final extracted = Directory('$outPath/${voice.folder}');
      if (!File('${extracted.path}/${voice.modelFile}').existsSync() ||
          !File('${extracted.path}/tokens.txt').existsSync()) {
        throw Exception('pacote incompleto');
      }
      final target = Directory(_folder(voice));
      if (target.existsSync()) target.deleteSync(recursive: true);
      extracted.renameSync(target.path);
      _versionFile(voice).writeAsStringSync('${voice.version}');
    } finally {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    }
  }

  /// Apaga o pacote da voz (a aula volta a usar a voz do sistema).
  Future<void> delete(NeuralVoice voice) async {
    final dir = Directory(_folder(voice));
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }

  Future<SendPort> _startWorker() async {
    final ready = ReceivePort();
    await Isolate.spawn(_workerMain, ready.sendPort);
    final first = await ready.first;
    ready.close();
    if (first is SendPort) return first;
    _worker = null; // tenta de novo na próxima fala
    throw Exception('voz neural não iniciou: $first');
  }
}

// Thread das vozes: carrega cada modelo uma vez e gera a fala pedida.
void _workerMain(SendPort ready) {
  try {
    sherpa.initBindings();
  } catch (e) {
    ready.send('$e');
    return;
  }
  final inbox = ReceivePort();
  ready.send(inbox.sendPort);
  final loaded = <String, sherpa.OfflineTts>{};
  inbox.listen((message) {
    final m = message as List;
    final folder = m[0] as String;
    final modelFile = m[1] as String;
    final text = m[2] as String;
    final speed = m[3] as double;
    final reply = m[4] as SendPort;
    try {
      final tts = loaded.putIfAbsent(
        folder,
        () => sherpa.OfflineTts(sherpa.OfflineTtsConfig(
          model: sherpa.OfflineTtsModelConfig(
            vits: sherpa.OfflineTtsVitsModelConfig(
              model: '$folder/$modelFile',
              tokens: '$folder/tokens.txt',
              dataDir: '$folder/espeak-ng-data',
            ),
            numThreads: 2,
            debug: false,
          ),
        )),
      );
      final audio = tts.generate(text: text, speed: speed);
      reply.send([
        TransferableTypedData.fromList([audio.samples]),
        audio.sampleRate,
        null,
      ]);
    } catch (e) {
      reply.send([null, 0, '$e']);
    }
  });
}
