/// Tipo de modelo de reconhecimento de fala (muda os arquivos e a config).
enum LocalSttKind { whisper, transducer }

/// Um modelo de reconhecimento de fala que roda no aparelho (sherpa-onnx).
/// EXPERIMENTAL: usado só no teste de qualidade em Configurações.
///
/// Nesta etapa os modelos são copiados à mão para o aparelho (adb push), na
/// pasta `stt_models/<folder>` ao lado das vozes. Se o teste mostrar que
/// vale a pena, o download pelo app vem depois.
class LocalSttModel {
  final String id;
  final String name;
  final String folder; // pasta do pacote, dentro de stt_models/
  final LocalSttKind kind;
  final String note;

  /// Reconhece vários idiomas. Os modelos só de inglês não servem aos outros.
  final bool multilingual;

  /// Download pelo app: endereço da pasta e arquivos (um a um, sem extrair
  /// pacote). Null nos modelos que só entram no teste, copiados à mão.
  final String? downloadBase;
  final List<String> files;
  final int sizeMb;
  const LocalSttModel({
    required this.id,
    required this.name,
    required this.folder,
    required this.kind,
    required this.note,
    this.multilingual = false,
    this.downloadBase,
    this.files = const [],
    this.sizeMb = 0,
  });
}

const localSttModels = [
  LocalSttModel(
    id: 'whisper-tiny-en',
    name: 'Whisper tiny (inglês)',
    folder: 'sherpa-onnx-whisper-tiny.en',
    kind: LocalSttKind.whisper,
    note: 'o menor e mais rápido; erra mais',
  ),
  LocalSttModel(
    id: 'whisper-base-en',
    name: 'Whisper base (inglês)',
    folder: 'sherpa-onnx-whisper-base.en',
    kind: LocalSttKind.whisper,
    note: 'meio-termo entre velocidade e acerto',
    // Licença MIT (OpenAI).
    downloadBase:
        'https://huggingface.co/csukuangfj/sherpa-onnx-whisper-base.en/resolve/main',
    files: [
      'base.en-tokens.txt',
      'base.en-encoder.int8.onnx',
      'base.en-decoder.int8.onnx',
    ],
    sizeMb: 153,
  ),
  LocalSttModel(
    id: 'parakeet-v2',
    name: 'Parakeet TDT 0.6B v2 (inglês)',
    folder: 'sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8',
    kind: LocalSttKind.transducer,
    note: 'o mais preciso em inglês; o mais pesado',
    downloadBase:
        'https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8/resolve/main',
    files: [
      'tokens.txt',
      'decoder.int8.onnx',
      'joiner.int8.onnx',
      'encoder.int8.onnx',
    ],
    sizeMb: 631,
  ),
  LocalSttModel(
    id: 'parakeet-v3',
    name: 'Parakeet TDT 0.6B v3 (multilíngue)',
    folder: 'sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8',
    kind: LocalSttKind.transducer,
    note: 'inglês, espanhol, francês, alemão, italiano e outros',
    multilingual: true,
    downloadBase:
        'https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8/resolve/main',
    files: [
      'tokens.txt',
      'decoder.int8.onnx',
      'joiner.int8.onnx',
      'encoder.int8.onnx',
    ],
    sizeMb: 671,
  ),
];

/// O modelo principal de reconhecimento no aparelho: o Parakeet v3,
/// multilíngue (os cinco idiomas do app). Na conversa ele também entende os
/// pedidos de ajuda e os comandos ditos em português.
/// Licença: CC-BY 4.0 (NVIDIA), exige citar a origem ao publicar.
LocalSttModel sttModelFor(String localeId) =>
    localSttModels.firstWhere((m) => m.id == 'parakeet-v3');

/// O modelo do exercício "Repetir frases": o mesmo da conversa (v3).
///
/// Histórico: o "Você pode passar o sal" no lugar de "Can you pass the salt"
/// parecia o v3 escrevendo em português, mas era o aluno dizendo a tradução
/// (a instrução não deixava claro que era para repetir em inglês). Trocar por
/// um modelo só de inglês foi um erro: o Parakeet v2 quase dobrava o tamanho
/// do app (~630 MB a mais) e não entendia os comandos em português; o Whisper
/// base, leve, errava palavras soltas ("Apple" virou "Purple"). Mantida como
/// função para trocar num lugar só, se um dia houver um modelo melhor.
LocalSttModel repetitionModelFor(String localeId) => sttModelFor(localeId);

/// Escolhe, entre os nomes de arquivo de uma pasta, o que contém [keyword] e
/// termina em .onnx, preferindo a versão int8 (menor e mais rápida).
String? pickModelFile(List<String> names, String keyword) {
  final matches = [
    for (final n in names)
      if (n.contains(keyword) && n.endsWith('.onnx')) n,
  ]..sort();
  if (matches.isEmpty) return null;
  return matches.firstWhere((n) => n.contains('int8'),
      orElse: () => matches.first);
}

/// O arquivo de símbolos do modelo (`tokens.txt` ou `<nome>-tokens.txt`).
String? pickTokensFile(List<String> names) {
  for (final n in names) {
    if (n == 'tokens.txt' || n.endsWith('-tokens.txt')) return n;
  }
  return null;
}
