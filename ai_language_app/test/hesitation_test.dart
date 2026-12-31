import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:ai_language_app/core/services/conversation_prompt.dart';
import 'package:ai_language_app/core/services/hesitation.dart';
import 'package:ai_language_app/core/services/whisper_audio.dart';
import 'package:ai_language_app/core/services/speech_segments.dart';
import 'package:ai_language_app/core/services/voice_commands.dart';
import 'package:ai_language_app/domain/models/session_config.dart';
import 'package:ai_language_app/domain/models/student_profile.dart';

void main() {
  test('comando em português escrito pelo som em inglês', () {
    expect(detectCommandLoosely('Repeater.'), VoiceCommand.repeatInstruction);
    expect(detectCommandLoosely('Repeat here.'),
        VoiceCommand.repeatInstruction);
    expect(detectCommandLoosely('Repetir'), VoiceCommand.repeatInstruction);
    expect(detectCommandLoosely('Proxima.'), VoiceCommand.next);
    expect(detectCommandLoosely('Prossima'), VoiceCommand.next);
    expect(detectCommandLoosely('Pausar'), VoiceCommand.pause);
    expect(detectCommandLoosely('Encerar.'), VoiceCommand.end);
    expect(detectCommandLoosely('Continua'), VoiceCommand.resume);
    // Outras falas não viram comando.
    expect(detectCommandLoosely('Apple'), isNull);
    expect(detectCommandLoosely('I would like a cup of coffee'), isNull);
    expect(detectCommandLoosely('Repeat after me, please, every day'), isNull);
    // Respeita os comandos permitidos no momento.
    expect(
        detectCommandLoosely('Repeater',
            allowed: const {VoiceCommand.resume, VoiceCommand.end}),
        isNull);
  });

  test('respostas curtas: uma palavra curta conta como fala', () {
    // 0,2 s de som forte (como "cat") e depois silêncio.
    Uint8List tone(int ms, int amplitude) {
      final n = 16000 * ms ~/ 1000;
      final data = ByteData(n * 2);
      for (var i = 0; i < n; i++) {
        data.setInt16(i * 2, i.isEven ? amplitude : -amplitude, Endian.little);
      }
      return data.buffer.asUint8List();
    }

    SpeechEndDetector listen(Duration minSpeech) {
      final d = SpeechEndDetector(minSpeech: minSpeech);
      d.add(tone(500, 0)); // silêncio antes
      d.add(tone(200, 6000)); // a palavra
      d.add(tone(300, 0));
      return d;
    }

    expect(listen(const Duration(milliseconds: 300)).heardSpeech, isFalse);
    expect(listen(const Duration(milliseconds: 150)).heardSpeech, isTrue);
  });

  test('tira palavras repetidas de quem está pensando', () {
    expect(removeHesitations('I I went to the park'),
        (text: 'I went to the park', found: true));
    expect(removeHesitations('I went to the, the park.'),
        (text: 'I went to the park.', found: true));
    expect(removeHesitations('I I I think so'),
        (text: 'I think so', found: true));
    expect(removeHesitations('Yesterday I went I went to the beach'),
        (text: 'Yesterday I went to the beach', found: true));
  });

  test('não mexe em fala sem repetição nem em repetições de propósito', () {
    expect(removeHesitations('I went to the park'),
        (text: 'I went to the park', found: false));
    expect(removeHesitations('It was very very good'),
        (text: 'It was very very good', found: false));
    expect(removeHesitations('Bye bye!'), (text: 'Bye bye!', found: false));
  });

  test('a dica não tem palavras de outro idioma', () {
    expect(isNativeOnly(hesitationTip), isTrue);
  });

  test('a IA não corrige frase longa nem hesitação', () {
    final text = conversationInstructions(
      const StudentProfile(
        targetLanguage: 'Inglês',
        cefrLevel: CefrLevel.a1,
        lastSessionConfig: SessionConfig(
            mode: SessionMode.continuous, speechRate: SpeechRate.normal),
      ),
      const SessionConfig(
          mode: SessionMode.continuous, speechRate: SpeechRate.normal),
    );
    expect(text, contains('apply ONLY to YOUR sentences'));
    expect(text, contains('Never correct hesitations'));
  });
}
