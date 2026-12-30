import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/core/services/groq_limit.dart';

void main() {
  test('lê a espera do cabeçalho retry-after', () {
    expect(parseRetryAfter('90', ''), const Duration(seconds: 90));
    expect(parseRetryAfter('2.5', ''),
        const Duration(milliseconds: 2500));
  });

  test('lê a espera do texto da resposta do Groq', () {
    expect(
        parseRetryAfter(null,
            'Rate limit reached. Please try again in 7m12.5s. Need more'),
        const Duration(minutes: 7, seconds: 12, milliseconds: 500));
    expect(parseRetryAfter(null, 'Please try again in 1h2m3s.'),
        const Duration(hours: 1, minutes: 2, seconds: 3));
    expect(parseRetryAfter(null, 'Please try again in 800ms.'),
        const Duration(minutes: 1)); // não entendeu: espera 1 minuto
    expect(parseRetryAfter(null, 'sem tempo'), const Duration(minutes: 1));
  });

  test('descreve a espera em português', () {
    expect(describeWait(const Duration(seconds: 30)), '30 segundos');
    expect(describeWait(const Duration(minutes: 7, seconds: 12)),
        '8 minutos');
    expect(describeWait(const Duration(hours: 1, minutes: 5)),
        '1 hora e 5 minutos');
  });

  test('o limite avisa enquanto dura e some ao limpar', () {
    final limit = GroqLimit.instance;
    limit.report(const Duration(minutes: 5));
    expect(limit.active, isTrue);
    expect(limit.notice.value, contains('limite gratuito'));
    limit.clear();
    expect(limit.active, isFalse);
    expect(limit.notice.value, isNull);
  });
}
