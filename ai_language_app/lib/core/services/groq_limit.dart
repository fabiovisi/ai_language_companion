import 'package:flutter/foundation.dart';

/// Tempo de espera pedido pelo Groq quando o limite gratuito acaba. Lê o
/// cabeçalho `retry-after` (segundos) ou o texto da resposta ("Please try
/// again in 7m12.5s"). Sem nenhum dos dois, assume 1 minuto.
Duration parseRetryAfter(String? header, String body) {
  final seconds = double.tryParse((header ?? '').trim());
  if (seconds != null && seconds > 0) {
    return Duration(milliseconds: (seconds * 1000).ceil());
  }
  final match = RegExp(
    r'try again in\s+(?:(\d+)h)?\s*(?:(\d+)m(?!s))?\s*(?:(\d+(?:\.\d+)?)s)?',
    caseSensitive: false,
  ).firstMatch(body);
  if (match != null) {
    final h = int.tryParse(match.group(1) ?? '') ?? 0;
    final m = int.tryParse(match.group(2) ?? '') ?? 0;
    final s = double.tryParse(match.group(3) ?? '') ?? 0;
    final total = Duration(
        hours: h, minutes: m, milliseconds: (s * 1000).ceil());
    if (total > Duration.zero) return total;
  }
  return const Duration(minutes: 1);
}

/// "7 minutos", "1 hora e 5 minutos", "30 segundos".
String describeWait(Duration wait) {
  if (wait.inSeconds < 90) {
    final s = wait.inSeconds < 1 ? 1 : wait.inSeconds;
    return '$s ${s == 1 ? 'segundo' : 'segundos'}';
  }
  final totalMinutes = (wait.inSeconds / 60).ceil();
  if (totalMinutes < 60) return '$totalMinutes minutos';
  final h = totalMinutes ~/ 60, m = totalMinutes % 60;
  final hours = '$h ${h == 1 ? 'hora' : 'horas'}';
  return m == 0 ? hours : '$hours e $m ${m == 1 ? 'minuto' : 'minutos'}';
}

/// O erro do reconhecimento veio do limite do Groq (e não, por exemplo, de um
/// modelo local sem texto)? Usado para só avisar do limite quando é a causa.
bool isGroqLimitError(String? error) =>
    error != null && (error.contains('429') || error.contains('limite do Groq'));

/// O limite gratuito do Groq acabou (HTTP 429). Enquanto durar a espera, o
/// app não envia mais nada (cada tentativa gasta limite) e avisa o aluno.
class GroqLimit {
  GroqLimit._();
  static final instance = GroqLimit._();

  DateTime? _until;

  /// Aviso para mostrar na tela; null quando não há limite em vigor.
  final notice = ValueNotifier<String?>(null);

  bool get active {
    final until = _until;
    if (until == null) return false;
    if (DateTime.now().isBefore(until)) return true;
    clear();
    return false;
  }

  Duration get remaining => active
      ? _until!.difference(DateTime.now())
      : Duration.zero;

  /// Texto para mostrar e falar (em português).
  String get message => 'O limite gratuito do Groq acabou. '
      'Tente de novo em ${describeWait(remaining)}.';

  void report(Duration wait) {
    _until = DateTime.now().add(wait);
    notice.value = message;
  }

  void clear() {
    _until = null;
    notice.value = null;
  }
}
