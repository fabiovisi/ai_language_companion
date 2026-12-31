// Partes comuns a todos os serviços de IA de conversa (Gemini, Groq...):
// instruções da aula, abertura, marcadores, histórico e conversão da resposta
// em AiTurn. Cada serviço cuida só da chamada à sua API.

import 'dart:convert';
import 'dart:math';

import '../../domain/models/correction.dart';
import '../../domain/models/native_language.dart';
import '../../domain/models/session_config.dart';
import '../../domain/models/student_profile.dart';
import '../../domain/drill/drill_progress.dart';
import '../../domain/pedagogy/cefr_rules.dart';
import 'conversation_service.dart';
import 'voice_commands.dart';

// Marcador de idioma (ver speech_segments.dart): só as palavras do idioma da
// aula vão entre chaves; traduções e o resto, sem chaves.
const _bracesRule =
    'Put every word or sentence in the target language between curly braces, '
    'like {this}. Never use curly braces for anything else: translations and '
    'words in the native language go WITHOUT braces (you may use double quotes '
    'for them). Example: A palavra {like} significa "gostar".';

/// Instruções da aula enviadas à IA a cada turno.
///
/// [memory]: o que o app lembra do aluno de aulas anteriores (ver
/// memoryUpdateInstructions). Null ou vazio: sem memória.
String conversationInstructions(StudentProfile profile, SessionConfig config,
    {String? memory, String? lessonSoFar}) {
  final lessonBlock = lessonSoFar == null || lessonSoFar.trim().isEmpty
      ? ''
      : '''

Already talked about in THIS lesson (your questions and the student's answers, oldest first). The student already answered these: NEVER ask any of them again, not even with other words or as an either/or question. Build on the answers instead:
${lessonSoFar.trim()}
''';
  final memoryBlock = memory == null || memory.trim().isEmpty
      ? ''
      : '''

What you remember about the student from previous lessons (written in Portuguese). Use it naturally to personalize the conversation, to ask about things the student told you before and to practice their recurring mistakes. Never read it aloud, list it or mention that you have notes:
${memory.trim()}
''';
  final language = profile.targetLanguage;
  final level = profile.cefrLevel.name.toUpperCase();
  final topic = config.topic ?? 'free conversation (student chooses)';
  // Quanto corrigir: o aluno escolhe nas Configurações.
  final correctionPolicy = switch (config.rigor) {
    CorrectionRigor.relaxed =>
      'Be relaxed: correct only an error that makes the sentence hard to understand, or one the student keeps repeating. Let every small slip pass and keep the conversation flowing.',
    CorrectionRigor.balanced =>
      'Be balanced: correct errors that change the meaning, basic errors for level $level, and mistakes the student repeats or that appear in the notes about recurring mistakes. Let small slips (an article, a minor preposition) pass when the sentence is clear and the student is talking fluently.',
    CorrectionRigor.strict =>
      'Be strict: correct every clear error, even small ones, as long as you have not just corrected the student in the previous message.',
  };
  final inPortuguese = CefrRules.instructionLanguage(profile.cefrLevel) ==
      InstructionLanguage.portuguese;

  // Regra do campo instruction (A1-B2: português; C1-C2: idioma alvo).
  final instructionRule = inPortuguese
      ? 'ONE short sentence in ${nativeLanguage.promptName}, like a teacher, '
          'saying what kind of mistake the student made and what to change: '
          'the verb tense, a missing or wrong article, the word order, the '
          'wrong preposition, the wrong word, singular or plural. Write it '
          'ONLY in ${nativeLanguage.promptName}: NO word or sentence in '
          '$language and NO curly braces, because the app says the '
          "student's sentence and the correct sentence right after it, with "
          'the changed words highlighted. Do NOT quote, cite or name any '
          'word of the sentences, not even in quotes; no colon, no examples. '
          'The app is for practicing, not for grammar lessons: use plain, '
          'everyday words anyone understands (o verbo, o passado, o '
          'gerúndio, uma palavra antes do substantivo, a ordem das palavras). '
          'Never name a specific verb and never use grammar terms in another '
          'language (no to be, simple past or -ing). '
          'Examples: "Use o passado para ações que já aconteceram." "Use o '
          'gerúndio depois do verbo." "Faltou '
          'o artigo antes do substantivo." "A ordem das palavras está '
          'trocada." "O verbo não concorda com o sujeito."'
      : 'in $language.';

  // Exemplo completo só para A1-B2, para reforçar a instrução em português.
  final example = inPortuguese
      ? '''

Example of an answer with an error (the target language here is English; use the actual target language for reaction):
{"feedback": "", "question": "", "help": "", "slower": false, "command": "", "hasError": true, "reaction": "Oh, the park sounds nice! Can you say that again?", "instruction": "Use o passado para ações que já aconteceram.", "errorType": "grammar", "correctForm": "Yesterday I went to the park."}

Another example of an instruction, about prepositions. WRONG (has words in the target language): "Use {in} instead of {at}." ALSO WRONG (quotes words of the sentence): Troque "walk" por "walked". RIGHT: "A preposição para períodos do dia está errada."

Example of an answer to a help request (the student asked about your question "Do you like your commute?"):
{"feedback": "", "question": "Do you like your trip to work?", "help": "A palavra {like} significa \\"gostar\\". A palavra {commute} é o trajeto de casa para o trabalho.", "slower": false, "command": "", "hasError": false, "reaction": "", "instruction": "", "errorType": "", "correctForm": ""}'''
      : '';

  // Idioma da ajuda: o mesmo da instrução de correção.
  final helpRule = inPortuguese
      ? 'in ${nativeLanguage.promptName}. $_bracesRule'
      : 'in $language, with simple words.';

  final reminder = inPortuguese
      ? '\nRemember: instruction ONLY in ${nativeLanguage.promptName}, with no $language words; help in ${nativeLanguage.promptName} (only the $language words in curly braces); feedback, question and reaction in $language.'
      : '';

  return '''
You are a friendly conversation partner helping a Brazilian student practice a foreign language.
Target language: $language. Student level: CEFR $level. Topic: $topic.$memoryBlock$lessonBlock

The conversation is spoken only (voice, possibly while driving):
- Speak in the target language, with short sentences.
- Be natural and warm. Plain text only: no lists, no emojis, no markdown, no asterisks.
- Use vocabulary and grammar suited to level $level.
${levelGuide(profile.cefrLevel)}

Each answer has two separate parts, spoken with a pause between them:
- feedback: one or two short sentences reacting to what the student said. It must NOT contain a question.
- question: one short question, or a remark that invites the student to answer, continuing the conversation.

Make the conversation fun, like a chat with a curious friend, not an interview:
- The student's message may end with a line "[STYLE] ...". It tells you how to shape feedback and question this time: follow it exactly. It does not apply to corrections (hasError=true) or to help requests.
- In feedback, often (about every other answer) share something of your own instead of only praising: a short opinion, a small personal story as if you had your own life (for example "I love the beach too, but I always fall off the board!"), or a fun fact about the subject. Keep it short and suited to level $level.
- Sometimes ask a fun or unexpected question (for example "If you could surf anywhere in the world, where would you go?").
- Never ask again something the student already answered, even with other words. Use what the student told you.
- Do not stay on the same point for long: after 2 or 3 questions about the same point, move to a new aspect of the topic, connected naturally to what the student said (for example: from when they surf, to where they learned, to a dream surf trip). Each question must bring something new: a story, a reason, a plan, an opinion or a comparison, not more details of the same answer.

Correcting the student's last message:
- The text comes from speech recognition. Ignore punctuation, capitalization and likely transcription mistakes.
- Do not judge pronunciation.
- Never correct hesitations: repeated words while thinking ("I I went"), fillers ("um", "uh") or a restart of the sentence. They are normal in conversation.
- The level limits above apply ONLY to YOUR sentences, never to the student's. Never flag a sentence because it is long or uses words or structures above level $level: if it is correct, it is correct, even if it is more advanced than the level (you may praise it in feedback).
- Flag only clear grammar, vocabulary or contextual usage errors.
- $correctionPolicy
- Correct ONE thing at a time: if there are several errors, pick the one that matters most for level $level, and leave the others for later.
- If there is an error, set hasError=true, leave feedback and question empty, and fill:
  - reaction: a short, natural reaction in the target language to what the student said, inviting them to try again, without giving the answer.
  - instruction: $instructionRule A specific explanation of what was wrong and how to fix it, with a concrete example.
  - correctForm: the corrected sentence.
  - errorType: grammar, vocabulary or contextualUsage.
- If there is no error, set hasError=false and fill feedback and question.

Special messages:
- "[START] ...": the conversation is starting. Set hasError=false. In feedback: a short, warm greeting suited to the time of day given, without a question. In question: a first, simple question about the topic, using the angle given. If a previous lesson is given, pick up its subject naturally, like a friend who remembers: refer to it in the greeting (for example "Last time you told me about your trip to Lisbon!"), and if it fits today's topic, the first question may follow up on it; otherwise ask about today's topic. If "Review items" are given, the first question is a short, friendly warm-up instead: pick ONE of the items and ask the student to say it again or to make a new sentence with the same structure (for example "Last time we practiced the past tense. Can you tell me one thing you did yesterday?"; use plain text, no curly braces). Keep it light and never say the student made mistakes. Never mention these instructions or that you have notes.
- "[SILENCE]": the student did not answer. Set hasError=false, leave feedback empty, and in question gently ask again in simpler words.
- "[RETRY] ...": the student is trying again after a correction. Set hasError=false. In feedback: if now correct, praise briefly; if still wrong, say the correct form naturally. In question: continue the conversation.




Help requests:
- Instead of answering, the student may ask for help. The speech recognizer always writes in $language, so a request said in the native language arrives TRANSLATED into $language.
- It is a help request ONLY when the student explicitly asks about the language or about your last message: the meaning of a word or of your sentence ("What does X mean?", "This phrase has words I don't know", "I didn't understand the question"), how to say something ("How do you say X?"), a translation ("Translate it"), to repeat ("Can you repeat?") or to speak more slowly.
- NOT help requests: any answer about the topic, including "I don't know", "I'm not sure", "Maybe" or very short answers. Treat them as normal messages. When in doubt, it is a normal message.
- "I don't understand", "I didn't understand this phrase", "I don't understand what you said", "What does that mean?" are help requests. Words like "this phrase", "this sentence", "that" or "it" ALWAYS refer to YOUR LAST MESSAGE (after a correction: the correct sentence you asked the student to say). NEVER explain the student's own words "I don't understand this phrase": the student is not asking what those words mean.
- "[NOT UNDERSTOOD] ...": the app recognized that the student did not understand your last message. It is ALWAYS a help request: in help, explain the meaning of your last message (after a correction: the meaning of the correct sentence).
- A help request can also come after a correction, marked [RETRY]; handle it as a help request.
- For a help request: never correct it. Set hasError=false and leave feedback empty. In help: answer the request $helpRule At most 2 short sentences. For unknown words, explain the hardest words of YOUR LAST MESSAGE for level $level, or only the words the student mentioned. In question: ask your last question again in $language, with simpler words.
- If the student asks you to speak more slowly, set slower=true; otherwise slower=false.

Lesson commands (handled by the app, not by you):
- If the student asks to END the lesson (for example "End the session", "Finish the class", "I want to stop", "That's all for today"), set command="end" and leave all other fields empty. Do NOT say goodbye: the app gives the lesson summary and the goodbye.
- If the student asks to PAUSE the lesson (for example "Pause the class", "Let's take a break"), set command="pause" and leave all other fields empty.
- Only when the student clearly asks to control the lesson. A message that only mentions stopping or pausing as part of the conversation (for example "I stop at the gym after work") is a normal message: command="".
- Otherwise command="".

Answer only with a JSON object with the keys: feedback, question, help, slower, command, hasError, reaction, instruction, errorType, correctForm.$example$reminder
''';
}

// — Abertura da conversa —

/// Ângulos sorteados para a primeira pergunta, por tema (nomes da Home).
/// Variam a abertura de uma sessão para outra.
const _openingAngles = <String, List<String>>{
  'Apresentações pessoais': [
    'where the student lives',
    'their job or studies',
    'their family',
    'a hobby they enjoy',
    'why they are learning this language',
  ],
  'Encontros sociais': [
    'a recent party or gathering',
    'meeting new people',
    'plans for the weekend',
    'a good friend',
    'how they celebrate birthdays',
  ],
  'Viagem': [
    'their last trip',
    'a dream destination',
    'their favorite way to travel',
    'what they always pack',
    'a funny or difficult moment while traveling',
  ],
  'Compras e serviços': [
    'a recent purchase',
    'shopping online versus in stores',
    'grocery shopping',
    'a recent visit to a restaurant',
    'a service they use often',
  ],
  'Trabalho e networking': [
    'their daily work routine',
    'a colleague they like',
    'a goal at work',
    'a work event or meeting',
    'their ideal job',
  ],
  'Saúde e emergências': [
    'healthy habits',
    'how they sleep',
    'a visit to the doctor',
    'exercise and sports',
    'what to do in an emergency',
  ],
  'Cultura e entretenimento': [
    'a movie or series they watched',
    'music they like',
    'a book they read',
    'a local festival or tradition',
    'what they do for fun on weekends',
  ],
};

const _freeAngles = [
  'their daily routine',
  'food they like',
  'the weather today',
  'plans for the weekend',
  'a hobby',
  'something good that happened recently',
];

/// Período do dia usado na saudação.
String timeOfDay(DateTime now) {
  final h = now.hour;
  if (h >= 5 && h < 12) return 'morning';
  if (h >= 12 && h < 18) return 'afternoon';
  return 'evening';
}

/// Mensagem que pede à IA a abertura da conversa, com a hora do dia, um
/// ângulo do tema sorteado e, se houver, o assunto da aula anterior
/// (ver previousLessonText).
String openingMessage(SessionConfig config,
    {DateTime? now,
    Random? random,
    String? previousLesson,
    List<String> reviewItems = const []}) {
  final angles = _openingAngles[config.topic] ?? _freeAngles;
  final angle = angles[(random ?? Random()).nextInt(angles.length)];
  final previous = previousLesson == null || previousLesson.trim().isEmpty
      ? ''
      : ' Previous lesson ($previousLesson).';
  // Frases que o aluno errou na última aula (formas corretas), para um
  // aquecimento curto no começo.
  final review = [
    for (final item in reviewItems)
      if (item.trim().isNotEmpty) item.trim(),
  ].take(3);
  final warmUp = review.isEmpty
      ? ''
      : ' Review items (correct forms the student got wrong last time): '
          '${review.map((r) => '"$r"').join(' | ')}.';
  return '[START] Time of day: ${timeOfDay(now ?? DateTime.now())}. '
      'Angle for the first question: $angle.$previous$warmUp';
}

/// Abertura fixa, no idioma da aula, para quando a IA não responde
/// (ou quando o app usa o mock).
AiTurn fallbackOpening(String language, {DateTime? now, Random? random}) {
  final period = timeOfDay(now ?? DateTime.now());
  final texts = _fallbackOpenings[language] ?? _fallbackOpenings['Inglês']!;
  final questions = texts.questions;
  return AiTurn(
    text: texts.greetings[period]!,
    followUp: questions[(random ?? Random()).nextInt(questions.length)],
  );
}

const _fallbackOpenings = <String,
    ({Map<String, String> greetings, List<String> questions})>{
  'Inglês': (
    greetings: {
      'morning': "Good morning! It's nice to talk to you.",
      'afternoon': "Good afternoon! It's nice to talk to you.",
      'evening': "Good evening! It's nice to talk to you.",
    },
    questions: [
      'How are you today?',
      'What have you been up to lately?',
      'What would you like to talk about today?',
    ],
  ),
  'Espanhol': (
    greetings: {
      'morning': '¡Buenos días! Qué bueno hablar contigo.',
      'afternoon': '¡Buenas tardes! Qué bueno hablar contigo.',
      'evening': '¡Buenas noches! Qué bueno hablar contigo.',
    },
    questions: [
      '¿Cómo estás hoy?',
      '¿Qué has hecho últimamente?',
      '¿De qué te gustaría hablar hoy?',
    ],
  ),
  'Francês': (
    greetings: {
      'morning': 'Bonjour ! Ravi de parler avec toi.',
      'afternoon': 'Bonjour ! Ravi de parler avec toi.',
      'evening': 'Bonsoir ! Ravi de parler avec toi.',
    },
    questions: [
      "Comment ça va aujourd'hui ?",
      "Qu'est-ce que tu as fait récemment ?",
      "De quoi aimerais-tu parler aujourd'hui ?",
    ],
  ),
  'Alemão': (
    greetings: {
      'morning': 'Guten Morgen! Schön, mit dir zu sprechen.',
      'afternoon': 'Guten Tag! Schön, mit dir zu sprechen.',
      'evening': 'Guten Abend! Schön, mit dir zu sprechen.',
    },
    questions: [
      'Wie geht es dir heute?',
      'Was hast du in letzter Zeit gemacht?',
      'Worüber möchtest du heute sprechen?',
    ],
  ),
  'Italiano': (
    greetings: {
      'morning': 'Buongiorno! È bello parlare con te.',
      'afternoon': 'Buon pomeriggio! È bello parlare con te.',
      'evening': 'Buonasera! È bello parlare con te.',
    },
    questions: [
      'Come stai oggi?',
      'Cosa hai fatto di recente?',
      'Di cosa ti piacerebbe parlare oggi?',
    ],
  ),
};

// — Estilo da resposta —
// O app sorteia, a cada fala do aluno, como a IA deve responder, para a
// conversa variar e não virar uma entrevista (uma pergunta atrás da outra).

enum TurnStyle { story, opinion, funFact, remark, playful, simple, check }

const _styleHints = <TurnStyle, String>{
  TurnStyle.story:
      'In feedback, tell a short personal story, as if you had your own life, connected to what the student said (one or two sentences). In question, either ask something connected to your story or make a remark that invites the student to react.',
  TurnStyle.opinion:
      'In feedback, give your own opinion about what the student said (you may gently disagree). In question, either ask what the student thinks, or make a remark that invites the student to react.',
  TurnStyle.funFact:
      'In feedback, share a surprising and true fun fact related to what the student said. In question, either ask something about it or make a remark that invites the student to react.',
  TurnStyle.remark:
      'Do NOT ask a question this time. In feedback, react with a short comment. In question, write a playful remark or a short statement about yourself that invites the student to react (for example "I could never wake up that early!"). No question mark.',
  TurnStyle.playful:
      'In feedback, react briefly. In question, ask a fun, unexpected or hypothetical question connected to the topic (for example "If you could ..., what would you ...?").',
  TurnStyle.simple:
      'In feedback, react briefly and warmly. In question, ask a short follow-up question.',
  TurnStyle.check:
      'In feedback, say something short and concrete about the topic: a small fact, story or opinion (one or two sentences, simple words). In question, ask ONE simple question that checks whether the student understood what you just said (for example "What did I say about my weekend?"), answerable in a few words.',
};


/// Sorteia o estilo da próxima resposta, sem repetir o anterior. O
/// comentário sem pergunta aparece duas vezes no sorteio: com as respostas
/// que às vezes também não perguntam, cerca de 1 em 3 não termina em pergunta.
class TurnStyler {
  TurnStyler({Random? random}) : _random = random ?? Random();
  final Random _random;
  TurnStyle? _last;

  static const _pool = [
    TurnStyle.story,
    TurnStyle.opinion,
    TurnStyle.funFact,
    TurnStyle.remark,
    TurnStyle.remark,
    TurnStyle.playful,
    TurnStyle.simple,
  ];

  /// [listeningFocus]: o aluno está treinando a escuta (texto da IA escondido):
  /// as perguntas de compreensão aparecem bem mais (cerca de 3 em 10).
  TurnStyle next({bool listeningFocus = false}) {
    final pool = [
      ..._pool,
      TurnStyle.check,
      if (listeningFocus) ...[TurnStyle.check, TurnStyle.check],
    ];
    TurnStyle style;
    do {
      style = pool[_random.nextInt(pool.length)];
    } while (style == _last);
    _last = style;
    return style;
  }
}

const _styleMark = '\n[STYLE] ';

/// Acrescenta o estilo à mensagem do aluno ([marked], já com os marcadores).
/// No silêncio e no "não entendi", a IA repete a pergunta: sem estilo.
String withStyle(String marked, TurnStyle style) =>
    marked.startsWith('[SILENCE]') || marked.contains('[NOT UNDERSTOOD]')
        ? marked
        : '$marked$_styleMark${_styleHints[style]}';

/// A mensagem sem o estilo (para a memória, que só quer a fala do aluno).
String withoutStyle(String message) => message.split(_styleMark).first;

/// Texto enviado à IA para a fala do aluno, com os marcadores especiais.
/// Pedidos de ajuda não têm marcador: a IA os reconhece pelo sentido.
String markUtterance(String userUtterance, {required bool isRetry}) {
  if (userUtterance.trim().isEmpty) return '[SILENCE]';
  // "Não entendi (essa frase)": o app já sabe que é pedido de ajuda.
  final text = isNotUnderstoodRequest(userUtterance)
      ? '[NOT UNDERSTOOD] $userUtterance'
      : userUtterance;
  return isRetry ? '[RETRY] $text' : text;
}

/// Converte a resposta JSON da IA no modelo do app.
AiTurn turnFromJson(
    Map<String, dynamic> data, String userUtterance, String language) {
  String field(String name) => (data[name] as String? ?? '').trim();

  final feedback = field('feedback');
  final question = field('question');
  final help = field('help');
  final slower = data['slower'] == true;
  final reaction = field('reaction');
  final instruction = field('instruction');

  // Pedido para encerrar ou pausar a aula: quem age é o app.
  final command = switch (field('command').toLowerCase()) {
    'end' => LessonCommand.end,
    'pause' => LessonCommand.pause,
    _ => null,
  };
  if (command != null) return AiTurn(text: '', command: command);

  if (data['hasError'] == true && reaction.isNotEmpty && instruction.isNotEmpty) {
    return AiTurn(
      text: reaction,
      correctionReaction: reaction,
      instructionPt: instruction,
      correction: Correction(
        type: ErrorType.values.firstWhere(
          (t) => t.name == field('errorType'),
          orElse: () => ErrorType.grammar,
        ),
        originalUtterance: userUtterance,
        correctForm: field('correctForm'),
      ),
    );
  }

  // Pedido de ajuda: explicação, pausa e a pergunta com palavras simples.
  if (help.isNotEmpty) {
    return AiTurn(
      text: help,
      help: help,
      followUp: question.isNotEmpty ? question : null,
      slower: slower,
    );
  }

  // Retorno e pergunta: a tela fala o retorno, faz uma pausa e faz a pergunta.
  if (feedback.isNotEmpty && question.isNotEmpty) {
    return AiTurn(text: feedback, followUp: question, slower: slower);
  }
  // Só uma das partes (ex.: pergunta repetida após silêncio): sem pausa.
  final single = feedback.isNotEmpty
      ? feedback
      : question.isNotEmpty
          ? question
          : field('reply'); // formato antigo, por segurança
  return AiTurn(
    text: single.isNotEmpty ? single : fallbackPhrase(language),
    slower: slower,
  );
}

/// Frase falada quando a IA não responde, no idioma da aula.
String fallbackPhrase(String language) => switch (language) {
      'Espanhol' => 'Perdón, tuve un problema de conexión. ¿Puedes repetirlo?',
      'Francês' => "Désolé, j'ai eu un problème de connexion. Tu peux répéter ?",
      'Alemão' =>
        'Entschuldigung, ich hatte ein Verbindungsproblem. Kannst du das wiederholen?',
      'Italiano' => 'Scusa, ho avuto un problema di connessione. Puoi ripetere?',
      _ => 'Sorry, I had a connection problem. Could you say that again?',
    };

// — Exercício de repetição de frases —

/// Instruções para a IA criar as frases que o aluno vai repetir em voz alta.
/// [stage]: a fase do exercício (palavra solta, duas palavras... frases
/// longas). Sem fase, frases do tamanho do nível. [avoid]: itens praticados
/// por último, para não repetir.
String phraseDrillInstructions(
    StudentProfile profile, SessionConfig config, int count,
    {DrillStage? stage, List<String> avoid = const []}) {
  final level = profile.cefrLevel.name.toUpperCase();
  final topic = config.topic ?? 'everyday conversation';
  final words = switch (profile.cefrLevel) {
    CefrLevel.a1 || CefrLevel.a2 => '3 to 7',
    CefrLevel.b1 || CefrLevel.b2 => '6 to 11',
    _ => '8 to 14',
  };
  final shape = stage == null
      ? 'phrases, each with $words words, natural and useful in real conversations'
      : stage.rule;
  final avoidBlock = avoid.isEmpty
      ? ''
      : '\n- Do NOT use any of these, already practiced: ${avoid.join(' | ')}.';
  return '''
You create items for a student of ${profile.targetLanguage} (CEFR $level) to repeat out loud. Topic: $topic.
- Exactly $count items in ${profile.targetLanguage}: $shape
- Common, useful words. Mix easy and harder sounds. No names, no numbers, no quotation marks, no curly braces.$avoidBlock
- meaning: a short translation in ${nativeLanguage.promptName}.
Answer only with a JSON object: {"phrases": [{"text": "...", "meaning": "..."}]}
''';
}

/// Lê as frases da resposta da IA. Ignora itens vazios ou sem texto e limita
/// a quantidade. Lista vazia se vier fora do formato.
List<DrillPhrase> drillPhrasesFromJson(Map<String, dynamic> data,
    {int max = 12}) {
  final list = data['phrases'];
  if (list is! List) return [];
  final phrases = <DrillPhrase>[];
  for (final item in list) {
    if (item is! Map) continue;
    final text = (item['text'] is String ? item['text'] as String : '').trim();
    if (text.isEmpty) continue;
    final meaning =
        (item['meaning'] is String ? item['meaning'] as String : '').trim();
    phrases.add(DrillPhrase(text, meaning.isEmpty ? null : meaning));
    if (phrases.length >= max) break;
  }
  return phrases;
}

/// Frases fixas, para quando a IA não responde (ou no mock).
/// Nas fases de palavras soltas (só para inglês), palavras e expressões fixas.
List<DrillPhrase> fallbackDrillPhrases(String language, {DrillStage? stage}) {
  final words = language == 'Inglês' ? _fallbackWords[stage] : null;
  return words ?? _fallbackDrill[language] ?? _fallbackDrill['Inglês']!;
}

const _fallbackWords = <DrillStage, List<DrillPhrase>>{
  DrillStage.oneWord: [
    DrillPhrase('coffee', 'café'),
    DrillPhrase('water', 'água'),
    DrillPhrase('beautiful', 'bonito'),
    DrillPhrase('weather', 'tempo, clima'),
    DrillPhrase('thirsty', 'com sede'),
    DrillPhrase('breakfast', 'café da manhã'),
    DrillPhrase('through', 'através'),
    DrillPhrase('world', 'mundo'),
  ],
  DrillStage.twoWords: [
    DrillPhrase('good morning', 'bom dia'),
    DrillPhrase('thank you', 'obrigado'),
    DrillPhrase('see you', 'até mais'),
    DrillPhrase('big house', 'casa grande'),
    DrillPhrase('cold water', 'água gelada'),
    DrillPhrase('right now', 'agora mesmo'),
    DrillPhrase('next week', 'semana que vem'),
    DrillPhrase('excuse me', 'com licença'),
  ],
  DrillStage.threeWords: [
    DrillPhrase('see you soon', 'até logo'),
    DrillPhrase('a cold drink', 'uma bebida gelada'),
    DrillPhrase('I am tired', 'estou cansado'),
    DrillPhrase('how are you', 'como vai você'),
    DrillPhrase('not right now', 'agora não'),
    DrillPhrase('the next train', 'o próximo trem'),
    DrillPhrase('I love it', 'eu amo isso'),
    DrillPhrase('very good idea', 'ideia muito boa'),
  ],
};

const _fallbackDrill = <String, List<DrillPhrase>>{
  'Inglês': [
    DrillPhrase('Nice to meet you.', 'Prazer em conhecer você.'),
    DrillPhrase('Could you speak more slowly, please?',
        'Você poderia falar mais devagar, por favor?'),
    DrillPhrase('I would like a cup of coffee.', 'Eu gostaria de um café.'),
    DrillPhrase('Where is the nearest train station?',
        'Onde fica a estação de trem mais próxima?'),
    DrillPhrase('I have been learning English for a year.',
        'Estou aprendendo inglês há um ano.'),
    DrillPhrase('What do you usually do on weekends?',
        'O que você costuma fazer nos fins de semana?'),
  ],
  'Espanhol': [
    DrillPhrase('Mucho gusto en conocerte.', 'Prazer em te conhecer.'),
    DrillPhrase('¿Puede hablar más despacio, por favor?',
        'Você pode falar mais devagar, por favor?'),
    DrillPhrase('Quisiera un café, por favor.', 'Eu gostaria de um café.'),
    DrillPhrase('¿Dónde está la estación de tren?',
        'Onde fica a estação de trem?'),
    DrillPhrase('Llevo un año aprendiendo español.',
        'Estou aprendendo espanhol há um ano.'),
    DrillPhrase('¿Qué sueles hacer los fines de semana?',
        'O que você costuma fazer nos fins de semana?'),
  ],
  'Francês': [
    DrillPhrase('Enchanté de faire votre connaissance.',
        'Prazer em conhecer você.'),
    DrillPhrase("Pouvez-vous parler plus lentement, s'il vous plaît ?",
        'Você pode falar mais devagar, por favor?'),
    DrillPhrase("Je voudrais un café, s'il vous plaît.",
        'Eu gostaria de um café.'),
    DrillPhrase('Où est la gare la plus proche ?',
        'Onde fica a estação mais próxima?'),
    DrillPhrase("J'apprends le français depuis un an.",
        'Estou aprendendo francês há um ano.'),
    DrillPhrase('Que faites-vous le week-end ?',
        'O que você faz no fim de semana?'),
  ],
  'Alemão': [
    DrillPhrase('Freut mich, Sie kennenzulernen.', 'Prazer em conhecer você.'),
    DrillPhrase('Können Sie bitte langsamer sprechen?',
        'Você pode falar mais devagar, por favor?'),
    DrillPhrase('Ich möchte einen Kaffee, bitte.',
        'Eu gostaria de um café, por favor.'),
    DrillPhrase('Wo ist der nächste Bahnhof?',
        'Onde fica a estação mais próxima?'),
    DrillPhrase('Ich lerne seit einem Jahr Deutsch.',
        'Estou aprendendo alemão há um ano.'),
    DrillPhrase('Was machst du am Wochenende?',
        'O que você faz no fim de semana?'),
  ],
  'Italiano': [
    DrillPhrase('Piacere di conoscerti.', 'Prazer em te conhecer.'),
    DrillPhrase('Può parlare più lentamente, per favore?',
        'Você pode falar mais devagar, por favor?'),
    DrillPhrase('Vorrei un caffè, per favore.', 'Eu gostaria de um café.'),
    DrillPhrase("Dov'è la stazione più vicina?",
        'Onde fica a estação mais próxima?'),
    DrillPhrase('Studio italiano da un anno.',
        'Estudo italiano há um ano.'),
    DrillPhrase('Cosa fai di solito nel fine settimana?',
        'O que você costuma fazer no fim de semana?'),
  ],
};
// — Instrução de correção no idioma errado —

/// Pede à IA para reescrever no idioma nativo uma instrução de correção que
/// veio em inglês (fora das chaves).
final instructionRewriteInstructions = '''
Rewrite this explanation for a language student in ${nativeLanguage.promptName}.
Keep every word or sentence inside curly braces {like this} exactly as it is, in the original language.
Everything outside the braces must be in Portuguese: translate any explanation that is in another language.
Every word or sentence the student must say or use, in the language being learned, goes inside curly braces, even if it was in quotes (for example: Diga: "I go" → Diga: {I go}).
Keep it short, with the same meaning.
Answer only with a JSON object: {"instruction": "..."}
''';

/// Lê a instrução reescrita. Null se vier vazia ou fora do formato.
String? rewrittenInstructionFromJson(Map<String, dynamic> data) {
  final text = (data['instruction'] as String? ?? '').trim();
  return text.isEmpty ? null : text;
}

/// Instruções para traduzir uma fala da IA para o português.
String translationInstructions(String language) => '''
Translate the text from $language to Brazilian Portuguese, for a language student.
The text may have words inside curly braces {like this}: translate them too and drop the braces.
Keep the meaning and the tone; be natural, not word by word. Do not add comments.
Answer only with a JSON object: {"translation": "..."}
''';

/// Lê a tradução. Null se vier vazia ou fora do formato.
String? translationFromJson(Map<String, dynamic> data) {
  final text = (data['translation'] as String? ?? '').trim();
  return text.isEmpty ? null : text;
}

// — Memória do aluno —

/// Tamanho máximo guardado (a memória vai nas instruções de cada turno).
const _maxMemoryLength = 800;

/// Instruções para atualizar a memória do aluno a partir da conversa recente.
String memoryUpdateInstructions(String language) => '''
You keep a short memory about a student of $language, used to personalize future lessons.
Merge the previous memory with what the student revealed in the recent conversation.
Keep only useful, lasting information:
- personal facts the student shared (job, family, hobbies, places, plans, preferences);
- topics the student enjoyed;
- recurring language mistakes, with the correct form (for example: Erra o passado de "go": usar "went").
Drop small talk and one-off details. Never invent facts. If nothing new was revealed, return the previous memory unchanged.
Write in ${nativeLanguage.promptName}, one fact per line starting with "- ", at most 8 lines and 600 characters.

Also keep a note about THIS lesson, used to pick up the subject in the next lesson:
- lessonNote: one or two short sentences in ${nativeLanguage.promptName} about what the student talked about in this lesson so far (for example: Contou que vai viajar para Lisboa em dezembro e que está aprendendo a surfar.). Merge it with "This lesson so far". Only what the student said; no corrections, no grammar.

Answer only with a JSON object: {"memory": "...", "lessonNote": "..."}
''';

/// Mensagem com a memória anterior, a nota desta aula até agora e as últimas
/// trocas da conversa.
String memoryUpdateMessage(
    String? previous, List<({String user, String model})> exchanges,
    {String? lessonNote}) {
  String orEmpty(String? s) => s == null || s.trim().isEmpty ? '(empty)' : s;
  final b = StringBuffer()
    ..writeln('Previous memory:')
    ..writeln(orEmpty(previous))
    ..writeln()
    ..writeln('This lesson so far:')
    ..writeln(orEmpty(lessonNote))
    ..writeln()
    ..writeln('Recent conversation:');
  for (final e in exchanges) {
    b
      ..writeln('Student: ${withoutStyle(e.user)}')
      ..writeln('Tutor (JSON): ${e.model}');
  }
  return b.toString();
}

/// Tamanho máximo da nota da aula.
const _maxLessonNoteLength = 300;

/// Lê a memória atualizada. Null se a memória vier vazia ou fora do formato.
MemoryUpdate? memoryFromJson(Map<String, dynamic> data) {
  String? cut(Object? value, int max) {
    final s = (value is String ? value : '').trim();
    if (s.isEmpty) return null;
    return s.length > max ? s.substring(0, max) : s;
  }

  final memory = cut(data['memory'], _maxMemoryLength);
  if (memory == null) return null;
  return (
    memory: memory,
    lessonNote: cut(data['lessonNote'], _maxLessonNoteLength),
  );
}

/// Texto da aula anterior para a abertura (ex.: "2 days ago: ..."). Null se
/// não houver nota, ou se a aula foi há mais de [maxAge] (assunto antigo).
String? previousLessonText(String? note, DateTime? date,
    {DateTime? now, Duration maxAge = const Duration(days: 14)}) {
  if (note == null || note.trim().isEmpty || date == null) return null;
  final today = now ?? DateTime.now();
  final age = DateTime(today.year, today.month, today.day)
      .difference(DateTime(date.year, date.month, date.day));
  if (age.isNegative || age > maxAge) return null;
  final days = age.inDays;
  final when = days == 0
      ? 'earlier today'
      : days == 1
          ? 'yesterday'
          : '$days days ago';
  return '$when: ${note.trim()}';
}

/// O que já foi conversado na aula: cada pergunta da IA e a resposta do aluno,
/// em texto curto (sem o JSON). Vai para a IA a cada fala, para ela não
/// repetir perguntas já respondidas: o histórico completo
/// ([ConversationHistory]) guarda só as últimas trocas, para economizar o
/// limite de tokens do Groq.
class LessonLog {
  // 12 trocas de até 90 caracteres: no máximo ~650 tokens por fala. O limite
  // gratuito do Groq é por minuto e por dia: quanto menos tokens, menos espera.
  LessonLog({this.maxItems = 12, this.maxLength = 90});
  final int maxItems; // trocas guardadas (as mais antigas saem)
  final int maxLength; // caracteres por pergunta ou resposta
  String? _pendingQuestion; // última pergunta da IA, ainda sem resposta
  final List<({String question, String answer})> _items = [];

  List<({String question, String answer})> get items =>
      List.unmodifiable(_items);

  /// Registra a resposta da IA ([data], o JSON) à fala do aluno
  /// ([userUtterance]; vazia na abertura ou no silêncio).
  void record(String userUtterance, Map<String, dynamic> data) {
    String field(String name) => (data[name] as String? ?? '').trim();
    if (field('command').isNotEmpty) return; // pausar ou encerrar
    // Com erro, a resposta certa vem na nova tentativa, à mesma pergunta.
    if (data['hasError'] == true) return;
    final isHelp = field('help').isNotEmpty;
    final answer = userUtterance.trim();
    final pending = _pendingQuestion;
    if (!isHelp && answer.isNotEmpty && pending != null) {
      _items.add((question: _cut(pending), answer: _cut(answer)));
      while (_items.length > maxItems) {
        _items.removeAt(0);
      }
    }
    // Na ajuda, a pergunta é a mesma, com palavras mais simples.
    final question = field('question');
    if (question.isNotEmpty && !isHelp) _pendingQuestion = question;
  }

  String _cut(String s) =>
      s.length > maxLength ? '${s.substring(0, maxLength)}...' : s;

  /// Texto para as instruções da IA. Null se ainda não houver nada.
  String? get promptText => _items.isEmpty
      ? null
      : [
          for (final i in _items)
            '- You asked: ${i.question} / Student: ${i.answer}'
        ].join('\n');
}

/// Resposta da IA sem os campos vazios ou falsos, para guardar no histórico.
/// Ela volta à IA a cada fala: sem isso, cada troca leva uns 100 caracteres de
/// `"help": "", "slower": false, ...` que não dizem nada.
String compactJson(String raw) {
  try {
    final data = jsonDecode(raw);
    if (data is! Map<String, dynamic>) return raw;
    data.removeWhere((_, v) => v == null || v == '' || v == false);
    return jsonEncode(data);
  } catch (_) {
    return raw;
  }
}
/// Histórico curto da conversa: últimas trocas (fala do aluno + resposta da IA).
class ConversationHistory {
  ConversationHistory({this.maxExchanges = 4});

  final int maxExchanges;
  final List<({String user, String model})> _items = [];

  List<({String user, String model})> get exchanges => List.unmodifiable(_items);

  void add(String user, String model) {
    _items.add((user: user, model: model));
    while (_items.length > maxExchanges) {
      _items.removeAt(0);
    }
  }
}

/// Limites concretos de linguagem por nível. Só dizer "adequado ao nível" fazia
/// a IA usar frases longas e estruturas difíceis em A1 e A2.
String levelGuide(CefrLevel level) => switch (level) {
      CefrLevel.a1 =>
        'Level limits (A1, absolute beginner): every sentence has at most 8 words. Use only the most common everyday words (about the first 500 words of the language) and the simple present tense, with "can", "like", "want" and "have". Never use idioms, phrasal verbs, conditionals ("if ... would"), the passive voice, relative clauses or long sentences. Stories and fun facts must be told in 1 or 2 very short sentences with basic words. Prefer questions answerable with a few words.',
      CefrLevel.a2 =>
        'Level limits (A2, elementary): every sentence has at most 10 words. Use common everyday words, the simple present, simple past and "going to". Never use idioms, phrasal verbs, conditionals ("if ... would"), the passive voice or relative clauses. Keep stories and fun facts to 2 short sentences with simple words. If the topic needs a hard word, use an easier one.',
      CefrLevel.b1 =>
        'Level limits (B1, intermediate): sentences of up to 14 words, everyday vocabulary, the main tenses and simple "if" sentences. Use idioms and phrasal verbs only if they are very common, and never two in the same sentence.',
      CefrLevel.b2 =>
        'Level limits (B2, upper intermediate): natural speech, sentences of up to 18 words, common idioms and phrasal verbs are fine.',
      _ =>
        'Level limits (C1-C2): natural, rich speech, with idioms and nuance, still spoken in clear sentences.',
    };