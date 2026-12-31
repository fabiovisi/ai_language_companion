// Tela da aula no formato de mensageiro: balões do aluno à direita e da IA à
// esquerda, e o "círculo" da IA no centro da barra inferior. O estado da aula
// é mostrado por cores (ver stateColor), não por ícones.
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;

import '../../app/brand.dart';
import '../../core/services/speech_segments.dart';
import '../common/app_screen.dart' show Layout;
import '../../domain/session/lesson_summary.dart';
import '../../domain/session/session_state.dart';

/// Cores da tela da aula (vêm do padrão visual do app, brand.dart).
abstract final class ChatColors {
  static const backgroundTop = AppColors.backgroundTop;
  static const background = AppColors.background;
  static const aiBubble = AppColors.surfaceHigh;
  static const aiBorder = AppColors.border;
  static const panel = AppColors.surface;
  static const text = AppColors.text;
  static const muted = AppColors.textMuted;
  static const target = Color(0xFF8FD8FF); // palavras no idioma da aula

  static const listening = AppColors.listening;
  static const speaking = AppColors.speaking;
  static const processing = AppColors.processing;
  static const correction = AppColors.correction;
  static const paused = AppColors.paused;
  static const interval = AppColors.interval;
  static const error = AppColors.error;
  static const help = AppColors.help;
  static const summary = AppColors.summary;
}

/// Cor que representa o estado da aula (círculo e contorno da tela).
Color stateColor(SessionState state, {bool correcting = false}) {
  if (correcting &&
      (state == SessionState.correcting || state == SessionState.aiSpeaking)) {
    return ChatColors.correction;
  }
  return switch (state) {
    SessionState.listening => ChatColors.listening,
    SessionState.aiSpeaking => ChatColors.speaking,
    SessionState.correcting => ChatColors.correction,
    SessionState.processing || SessionState.preparing => ChatColors.processing,
    SessionState.interval => ChatColors.interval,
    SessionState.paused || SessionState.ended => ChatColors.paused,
    SessionState.noPermission ||
    SessionState.noConnectivity ||
    SessionState.reconnecting => ChatColors.error,
    _ => ChatColors.speaking,
  };
}

enum ChatKind {
  ai, // fala da IA no idioma da aula
  help, // explicação de um pedido de ajuda
  correction, // instrução de correção
  summary, // resumo da aula
  user, // fala do aluno
  command, // fala do aluno que foi um comando (texto em português)
  system, // aviso do app (ex.: aula pausada)
  result, // nota de clareza de uma frase repetida (exercício de repetição)
}

/// Avaliação de uma frase do aluno, mostrada por um ícone ao lado do balão.
enum SpeechMark {
  correct, // a frase estava certa
  attention, // certa, mas com algo a melhorar (ex.: palavras repetidas)
  error, // tinha erro: a correção vem logo em seguida
}

/// Uma mensagem da conversa.
class ChatMessage {
  final ChatKind kind;
  final String text; // com as chaves do marcador de idioma, se houver
  final String? sentence; // ajuda: a frase sobre a qual o aluno perguntou
  final String? hint; // correção: o que fazer agora
  final LessonSummary? summary;
  final int? score; // nota de clareza (0 a 100), no balão de resultado
  // Correção em blocos (A1-B2): o que o aluno disse e a forma certa. [text]
  // traz só a explicação.
  final String? said;
  final String? correct;
  // Frase do aluno: a avaliação e, na de atenção, o que melhorar (aparece ao
  // tocar na frase).
  final SpeechMark? mark;
  final String? markNote;
  // Fala da IA: a tradução, mostrada no próprio balão (exercício de repetir).
  final String? translation;
  // Fala da IA ainda escondida: [text] traz só as bolinhas ("•••• •••••").
  final bool masked;

  const ChatMessage(
    this.kind,
    this.text, {
    this.sentence,
    this.hint,
    this.summary,
    this.score,
    this.said,
    this.correct,
    this.mark,
    this.markNote,
    this.translation,
    this.masked = false,
  });

  /// A mesma frase, com a avaliação.
  ChatMessage withMark(SpeechMark mark, {String? note}) => ChatMessage(
        kind,
        text,
        sentence: sentence,
        hint: hint,
        summary: summary,
        score: score,
        said: said,
        correct: correct,
        mark: mark,
        markNote: note,
        translation: translation,
        masked: masked,
      );

  bool get fromUser => kind == ChatKind.user || kind == ChatKind.command;

  bool sameAs(ChatMessage other) => kind == other.kind && text == other.text;
}

/// Quem está "digitando": a IA processando, ou o aluno falando.
enum ChatActivity { none, aiThinking, userSpeaking }

const _bodyStyle = AppText.body;

/// Balão de uma mensagem.
class ChatBubble extends StatelessWidget {
  final ChatMessage message;
  // Primeira fala de uma sequência do mesmo lado: mais espaço acima.
  final bool spaced;
  // Modo só áudio: a fala da IA aparece escondida; tocar mostra o texto.
  final bool hidden;
  final VoidCallback? onReveal;
  const ChatBubble({
    super.key,
    required this.message,
    this.spaced = true,
    this.hidden = false,
    this.onReveal,
  });

  @override
  Widget build(BuildContext context) {
    final m = message;
    if (hidden && m.kind == ChatKind.ai) {
      return _BubbleFrame(
        user: false,
        spaced: spaced,
        child: InkWell(
          onTap: onReveal,
          borderRadius: BorderRadius.circular(Radii.s),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.graphic_eq_rounded,
                color: ChatColors.muted,
                size: 22,
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  'Toque para ver o texto',
                  style: AppText.body.copyWith(
                    color: ChatColors.muted,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (m.kind == ChatKind.system) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Center(
          child: Text(
            m.text,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              color: ChatColors.muted,
              letterSpacing: 0.2,
            ),
          ),
        ),
      );
    }

    final (accent, label) = switch (m.kind) {
      ChatKind.help => (ChatColors.help, 'Ajuda'),
      ChatKind.correction => (ChatColors.correction, 'Correção'),
      ChatKind.summary => (ChatColors.summary, 'Resumo da aula'),
      ChatKind.result => (scoreColor(m.score ?? 0), 'Clareza'),
      _ => (null, null),
    };
    final user = m.fromUser;

    return _BubbleFrame(
      user: user,
      accent: accent,
      spaced: spaced,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (label != null) ...[
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: AppText.label.copyWith(
                    color: accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
          ],
          _content(m),
        ],
      ),
    );
  }

  Widget _content(ChatMessage m) {
    switch (m.kind) {
      case ChatKind.command:
        return Text(
          m.text,
          style: _bodyStyle.copyWith(
            fontStyle: FontStyle.italic,
            color: ChatColors.text.withValues(alpha: 0.85),
          ),
        );
      case ChatKind.help:
        return _HelpContent(message: m);
      case ChatKind.correction:
        if (m.correct != null) return _CorrectionBlocks(message: m);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            TargetText(m.text, style: _bodyStyle),
            if (m.hint != null) ...[
              const SizedBox(height: 8),
              Text(
                m.hint!,
                style: const TextStyle(fontSize: 13, color: ChatColors.muted),
              ),
            ],
          ],
        );
      case ChatKind.summary:
        return _SummaryContent(summary: m.summary!);
      case ChatKind.result:
        return _ResultContent(message: m);
      default:
        // Fala escondida (exercício): as bolinhas, apagadas e espaçadas.
        if (m.masked) {
          return Text(m.text,
              style: _bodyStyle.copyWith(
                  color: ChatColors.muted, letterSpacing: 3, fontSize: 18));
        }
        final translation = m.translation;
        if (translation == null) {
          return Text(displayText(m.text), style: _bodyStyle);
        }
        // Com tradução (exercício): o item em destaque e, embaixo, a
        // tradução em azul com o ícone.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(displayText(m.text),
                style: _bodyStyle.copyWith(
                    fontSize: 19, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.translate_rounded,
                    size: 16, color: ChatColors.help),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    translation,
                    style: const TextStyle(
                      fontSize: 15,
                      color: ChatColors.help,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
    }
  }
}

/// O item escondido: cada letra vira uma bolinha, e os espaços e a
/// pontuação ficam (dá ideia do tamanho sem mostrar o texto).
/// Ex.: 'cold water' → '•••• •••••'.
String maskText(String text) =>
    text.replaceAll(RegExp(r'[\p{L}\p{N}]', unicode: true), '•');

/// Correção em blocos: a explicação, a frase do aluno e a forma certa, com as
/// palavras que mudam destacadas nas duas (as erradas em vermelho, as certas
/// em verde, em negrito e com fundo).
class _CorrectionBlocks extends StatelessWidget {
  final ChatMessage message;
  const _CorrectionBlocks({required this.message});

  Widget _sentence(String label, String sentence, List<String> words,
      Color color) {
    final base = _bodyStyle.copyWith(color: ChatColors.target, height: 1.4);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label,
            style: const TextStyle(fontSize: 13, color: ChatColors.muted)),
        const SizedBox(height: 2),
        Text.rich(TextSpan(children: [
          for (final part in highlightWords(sentence, words))
            TextSpan(
              text: part.text,
              style: part.highlight
                  ? base.copyWith(
                      color: color,
                      fontWeight: FontWeight.w800,
                      backgroundColor: color.withValues(alpha: 0.16),
                    )
                  : base,
            ),
        ])),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = message;
    final said = m.said ?? '';
    final correct = m.correct!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(m.text, style: _bodyStyle),
        if (said.isNotEmpty) ...[
          const SizedBox(height: 10),
          _sentence('Você disse', said, changedWords(said, correct),
              ChatColors.error),
        ],
        const SizedBox(height: 10),
        _sentence('O certo é', correct, changedWords(correct, said),
            ChatColors.listening),
        if (m.hint != null) ...[
          const SizedBox(height: 10),
          Text(m.hint!,
              style: const TextStyle(fontSize: 13, color: ChatColors.muted)),
        ],
      ],
    );
  }
}

/// Cor de cada avaliação: verde (certa), âmbar (atenção), vermelho (erro).
Color speechMarkColor(SpeechMark mark) => switch (mark) {
      SpeechMark.correct => ChatColors.listening,
      SpeechMark.attention => ChatColors.processing,
      SpeechMark.error => ChatColors.error,
    };

/// Ícone da avaliação de uma frase do aluno.
class SpeechMarkIcon extends StatelessWidget {
  final SpeechMark mark;
  const SpeechMarkIcon(this.mark, {super.key});

  @override
  Widget build(BuildContext context) {
    final (icon, label) = switch (mark) {
      SpeechMark.correct => (Icons.check_circle_rounded, 'Frase correta'),
      SpeechMark.attention => (
          Icons.error_rounded,
          'Frase com atenção: toque para ver'
        ),
      SpeechMark.error => (Icons.cancel_rounded, 'Frase com erro'),
    };
    return Semantics(
      label: label,
      child: Icon(icon, size: 22, color: speechMarkColor(mark)),
    );
  }
}

/// Moldura do balão: cor, cantos e largura máxima.
class _BubbleFrame extends StatelessWidget {
  final bool user;
  final Color? accent;
  final bool spaced; // primeira fala de uma sequência: mais espaço acima
  final Widget child;
  const _BubbleFrame({
    required this.user,
    required this.child,
    this.accent,
    this.spaced = true,
  });

  @override
  Widget build(BuildContext context) {
    final accent = this.accent;
    final radius = BorderRadius.only(
      topLeft: const Radius.circular(20),
      topRight: const Radius.circular(20),
      bottomLeft: Radius.circular(user ? 20 : 6),
      bottomRight: Radius.circular(user ? 6 : 20),
    );
    return Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: LayoutBuilder(
        builder: (context, constraints) => ConstrainedBox(
          constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.86),
          child: Container(
            margin: EdgeInsets.only(top: spaced ? 12 : 3, bottom: 0),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              gradient: user ? AppColors.brandGradient : null,
              color: user
                  ? null
                  : accent == null
                  ? ChatColors.aiBubble
                  : Color.alphaBlend(
                      accent.withValues(alpha: 0.10),
                      ChatColors.aiBubble,
                    ),
              borderRadius: radius,
              border: user
                  ? null
                  : Border.all(
                      color:
                          accent?.withValues(alpha: 0.45) ??
                          ChatColors.aiBorder,
                    ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Balão com três pontos animados: a IA pensando, ou o aluno falando.
class TypingBubble extends StatefulWidget {
  final bool user;
  final Color color;
  const TypingBubble({super.key, required this.user, required this.color});

  @override
  State<TypingBubble> createState() => _TypingBubbleState();
}

class _TypingBubbleState extends State<TypingBubble>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _BubbleFrame(
      user: widget.user,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                width: 8,
                height: 8,
                margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color.withValues(
                    alpha:
                        0.35 +
                        0.65 *
                            (0.5 +
                                0.5 *
                                    math.sin(
                                      (_controller.value - i * 0.18) *
                                          2 *
                                          math.pi,
                                    )),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Texto com as palavras do idioma da aula (entre chaves) em destaque.
class TargetText extends StatelessWidget {
  final String text;
  final TextStyle style;
  const TargetText(this.text, {super.key, required this.style});

  @override
  Widget build(BuildContext context) {
    final segments = <InlineSpan>[];
    var last = 0;
    for (final match in RegExp(r'\{([^{}]*)\}').allMatches(text)) {
      if (match.start > last) {
        segments.add(TextSpan(text: text.substring(last, match.start)));
      }
      segments.add(
        TextSpan(
          text: match.group(1),
          style: const TextStyle(
            color: ChatColors.target,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
      last = match.end;
    }
    if (last < text.length) segments.add(TextSpan(text: text.substring(last)));
    return Text.rich(TextSpan(style: style, children: segments));
  }
}

class _HelpContent extends StatelessWidget {
  final ChatMessage message;
  const _HelpContent({required this.message});

  @override
  Widget build(BuildContext context) {
    final sentence = message.sentence;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (sentence != null && sentence.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.fromLTRB(10, 2, 0, 2),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: ChatColors.help.withValues(alpha: 0.7),
                  width: 3,
                ),
              ),
            ),
            child: Text.rich(
              TextSpan(
                style: const TextStyle(
                  fontSize: 14.5,
                  fontStyle: FontStyle.italic,
                  color: ChatColors.muted,
                  height: 1.35,
                ),
                children: [
                  for (final part in highlightWords(
                    displayText(sentence),
                    targetWords(message.text),
                  ))
                    TextSpan(
                      text: part.text,
                      style: part.highlight
                          ? const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontStyle: FontStyle.normal,
                              color: ChatColors.target,
                            )
                          : null,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        TargetText(message.text, style: _bodyStyle),
      ],
    );
  }
}

/// Cor da nota de clareza: verde-água (ótimo), âmbar (bom) e laranja (treinar).
Color scoreColor(int percent) => percent >= 85
    ? ChatColors.listening
    : percent >= 60
        ? ChatColors.processing
        : ChatColors.correction;

/// Balão da nota de clareza: a nota grande, o comentário e o que treinar.
class _ResultContent extends StatelessWidget {
  final ChatMessage message;
  const _ResultContent({required this.message});

  @override
  Widget build(BuildContext context) {
    final percent = message.score ?? 0;
    final color = scoreColor(percent);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$percent%',
              style: AppText.display.copyWith(fontSize: 30, color: color),
            ),
            const SizedBox(width: Space.m),
            Flexible(child: Text(message.text, style: _bodyStyle)),
          ],
        ),
        if (message.hint != null) ...[
          const SizedBox(height: Space.xs),
          Text(message.hint!, style: AppText.caption),
        ],
      ],
    );
  }
}

class _SummaryContent extends StatelessWidget {
  final LessonSummary summary;
  const _SummaryContent({required this.summary});

  @override
  Widget build(BuildContext context) {
    const label = AppText.label;
    const body = TextStyle(fontSize: 15.5, color: ChatColors.text, height: 1.4);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${summary.durationLabel} de prática · ${summary.answers} '
          '${summary.answers == 1 ? 'fala' : 'falas'}',
          style: const TextStyle(fontSize: 15, color: ChatColors.text),
        ),
        const SizedBox(height: 12),
        const Text('Para revisar', style: label),
        const SizedBox(height: 4),
        if (summary.corrections.isEmpty)
          const Text(
            'Nenhuma correção hoje.',
            style: TextStyle(fontSize: 15, color: ChatColors.muted),
          )
        else
          for (final c in summary.corrections) Text('• $c', style: body),
        if (summary.words.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text('Palavras novas', style: label),
          const SizedBox(height: 4),
          Text(summary.words.join(' · '), style: body),
        ],
      ],
    );
  }
}

/// Quanto o "organismo" da IA se mexe em cada estado: 0 = quase parado,
/// 1 = bem agitado. [pulse]: batida rápida (processando).
({double energy, double pulse}) orbMotion(SessionState state) =>
    switch (state) {
      SessionState.aiSpeaking => (energy: 1.0, pulse: 0.0),
      SessionState.correcting => (energy: 0.85, pulse: 0.0),
      SessionState.processing ||
      SessionState.preparing => (energy: 0.55, pulse: 1.0),
      SessionState.listening => (energy: 0.6, pulse: 0.0),
      SessionState.interval => (energy: 0.3, pulse: 0.0),
      SessionState.paused || SessionState.ended => (energy: 0.12, pulse: 0.0),
      _ => (energy: 0.4, pulse: 0.0),
    };

/// O "organismo" da IA: camadas translúcidas que mudam de forma, giram e
/// respiram o tempo todo, na cor do estado da aula. A troca de cor e de
/// agitação é suave. [progress]: anel do intervalo (1.0 = tempo inteiro
/// pela frente), ou null fora do intervalo.
class AiOrb extends StatefulWidget {
  final Color color;
  final double energy; // 0 a 1 (ver orbMotion)
  final double pulse; // 0 a 1
  // Volume da voz neste instante (0 a 1): o círculo pulsa com ele.
  final ValueListenable<double>? level;
  final double? progress;
  final double size;
  final VoidCallback? onTap;

  const AiOrb({
    super.key,
    required this.color,
    this.energy = 0.5,
    this.pulse = 0,
    this.level,
    this.progress,
    this.size = 68,
    this.onTap,
  });

  @override
  State<AiOrb> createState() => _AiOrbState();
}

class _AiOrbState extends State<AiOrb> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _frame = ValueNotifier<int>(0);
  double _time = 0; // segundos "de movimento" (andam mais rápido se agitado)
  Duration _last = Duration.zero;
  late Color _color = widget.color;
  late double _energy = widget.energy;
  late double _pulse = widget.pulse;
  double _level = 0; // volume suavizado da voz

  // Agitação de agora: a do estado, mais o que a voz acrescenta.
  double get _vigor => (_energy + _level * 0.7).clamp(0.0, 1.3);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    // Aproxima aos poucos a cor e a agitação do estado atual.
    const ease = 0.06;
    _color = Color.lerp(_color, widget.color, ease)!;
    _energy += (widget.energy - _energy) * ease;
    _pulse += (widget.pulse - _pulse) * ease;
    final target = widget.level?.value ?? 0.0;
    // Sobe rápido com a voz e desce devagar, como um medidor.
    _level += (target - _level) * (target > _level ? 0.5 : 0.15);
    _time += dt * (0.35 + 0.9 * _vigor);
    _frame.value++;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final ring = size + 20;
    final box = size * 1.9;
    return GestureDetector(
      onTap: widget.onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox.square(
        dimension: box,
        child: Stack(
          alignment: Alignment.center,
          children: [
            RepaintBoundary(
              child: CustomPaint(
                size: Size.square(box),
                painter: _OrbPainter(this),
              ),
            ),
            if (widget.progress != null)
              SizedBox.square(
                dimension: ring,
                child: CircularProgressIndicator(
                  value: widget.progress,
                  strokeWidth: 2.5,
                  strokeCap: StrokeCap.round,
                  color: widget.color,
                  backgroundColor: widget.color.withValues(alpha: 0.12),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _OrbPainter extends CustomPainter {
  final _AiOrbState s;
  _OrbPainter(this.s) : super(repaint: s._frame);

  // Camadas: deslocamento de matiz, sentido do giro e fase própria.
  static const _layers = [
    (hue: 0.0, spin: 0.35, phase: 0.0, scale: 1.0),
    (hue: 28.0, spin: -0.27, phase: 1.7, scale: 0.94),
    (hue: -30.0, spin: 0.21, phase: 3.1, scale: 0.9),
    (hue: 55.0, spin: -0.42, phase: 4.6, scale: 0.78),
  ];

  Color _shift(Color c, double degrees, {double light = 0}) {
    final hsl = HSLColor.fromColor(c);
    return hsl
        .withHue((hsl.hue + degrees) % 360)
        .withLightness((hsl.lightness + light).clamp(0.0, 1.0))
        .toColor();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final t = s._time;
    final energy = s._vigor;
    final color = s._color;
    final base = s.widget.size / 2;
    // Respiração lenta, uma batida mais rápida ao processar e, com a voz,
    // um inchaço que acompanha o volume.
    final breath =
        1 +
        0.04 * math.sin(t * 1.3) +
        0.07 * s._pulse * math.max(0, math.sin(t * 6.0)) +
        0.14 * s._level;
    final r = base * breath;

    // Brilho em volta, que se dissolve no fundo.
    canvas.drawCircle(
      c,
      r * 1.85,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: 0.30 + 0.15 * energy),
            color.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r * 1.85)),
    );

    // Camadas que mudam de forma e se somam na luz (como no Siri).
    final layerPaint = Paint()..blendMode = BlendMode.screen;
    for (final l in _layers) {
      // Cada camada vaga um pouco em volta do centro: o contorno muda.
      final drift = r * (0.05 + 0.07 * energy);
      final center =
          c +
          Offset(math.cos(t * 0.53 + l.phase), math.sin(t * 0.61 + l.phase)) *
              drift;
      final path = _blob(center, r * l.scale, t, l.phase, l.spin, energy);
      final layerColor = _shift(color, l.hue);
      layerPaint.shader = RadialGradient(
        center: Alignment(
          0.25 * math.cos(t * 0.7 + l.phase),
          0.25 * math.sin(t * 0.9 + l.phase),
        ),
        colors: [
          _shift(layerColor, 0, light: 0.12).withValues(alpha: 0.6),
          layerColor.withValues(alpha: 0.38),
          layerColor.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.6, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: r * 1.15));
      canvas.drawPath(path, layerPaint);
    }

    // Núcleo claro, que pulsa de leve.
    final core = r * (0.34 + 0.05 * math.sin(t * 2.1));
    canvas.drawCircle(
      c,
      core,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.22 + 0.2 * energy),
            _shift(color, 0, light: 0.3).withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: core)),
    );
  }

  // Forma orgânica: um círculo cujo raio ondula com várias frequências.
  Path _blob(
    Offset c,
    double r,
    double t,
    double phase,
    double spin,
    double energy,
  ) {
    const points = 72;
    final amp = 0.03 + 0.11 * energy;
    final path = Path();
    for (var i = 0; i <= points; i++) {
      final a = i / points * 2 * math.pi;
      final wobble =
          math.sin(2 * a + t * 1.1 + phase) * 0.5 +
          math.sin(3 * a - t * 1.7 + phase * 1.3) * 0.33 +
          math.sin(5 * a + t * 2.3 + phase * 0.7) * 0.17;
      final radius = r * (1 + amp * wobble);
      final angle = a + t * spin;
      final p = c + Offset(math.cos(angle), math.sin(angle)) * radius;
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    return path..close();
  }

  @override
  bool shouldRepaint(covariant _OrbPainter old) => false;
}

/// Contorno de luz em volta da tela, na cor do estado da aula (como o do
/// Siri): a luz corre devagar pela borda e fica mais forte e rápida quando a
/// IA está agitada. Não recebe toques.
class ScreenGlow extends StatefulWidget {
  final Color color;
  final double energy; // 0 a 1 (ver orbMotion)
  final double pulse; // 0 a 1
  // Volume da voz neste instante (0 a 1): a luz da borda acompanha.
  final ValueListenable<double>? level;

  const ScreenGlow({
    super.key,
    required this.color,
    this.energy = 0.5,
    this.pulse = 0,
    this.level,
  });

  @override
  State<ScreenGlow> createState() => _ScreenGlowState();
}

class _ScreenGlowState extends State<ScreenGlow>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _frame = ValueNotifier<int>(0);
  double _time = 0;
  Duration _last = Duration.zero;
  late Color _color = widget.color;
  late double _energy = widget.energy;
  late double _pulse = widget.pulse;
  double _level = 0; // volume suavizado da voz

  double get _vigor => (_energy + _level * 0.7).clamp(0.0, 1.3);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      final dt = (elapsed - _last).inMicroseconds / 1e6;
      _last = elapsed;
      const ease = 0.05;
      _color = Color.lerp(_color, widget.color, ease)!;
      _energy += (widget.energy - _energy) * ease;
      _pulse += (widget.pulse - _pulse) * ease;
      final target = widget.level?.value ?? 0.0;
      _level += (target - _level) * (target > _level ? 0.5 : 0.15);
      _time += dt * (0.4 + 0.8 * _vigor);
      _frame.value++;
    })..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(painter: _GlowPainter(this), size: Size.infinite),
    ),
  );
}

class _GlowPainter extends CustomPainter {
  final _ScreenGlowState s;
  _GlowPainter(this.s) : super(repaint: s._frame);

  Color _hue(Color c, double degrees) {
    final hsl = HSLColor.fromColor(c);
    return hsl.withHue((hsl.hue + degrees) % 360).toColor();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = s._time;
    final energy = s._vigor;
    final color = s._color;
    // Intensidade: respira devagar; ao processar, bate mais rápido; com a
    // voz, acompanha o volume.
    final strength =
        (0.45 + 0.55 * energy + 0.25 * s._level) *
        (0.85 +
            0.15 * math.sin(t * 1.4) +
            0.25 * s._pulse * math.max(0, math.sin(t * 6.0)));

    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(1.5),
      const Radius.circular(28),
    );
    // Luz que corre pela borda: tons vizinhos da cor do estado, girando.
    final shader = SweepGradient(
      transform: GradientRotation(t * 0.6),
      colors: [
        color,
        _hue(color, 35),
        color.withValues(alpha: 0.35),
        _hue(color, -35),
        color,
      ],
    ).createShader(rect);

    double a(double v) => (v * strength).clamp(0.0, 1.0);
    // Brilho largo e difuso, para dentro da tela.
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 18 + 16 * energy
        ..shader = shader
        ..colorFilter = ColorFilter.mode(
          Colors.white.withValues(alpha: a(0.85)),
          BlendMode.modulate,
        )
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22),
    );
    // Linha fina e mais nítida na borda.
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..shader = shader
        ..colorFilter = ColorFilter.mode(
          Colors.white.withValues(alpha: a(0.9)),
          BlendMode.modulate,
        ),
    );
  }

  @override
  bool shouldRepaint(covariant _GlowPainter old) => false;
}

/// Botão de um canto da barra inferior: ícone e uma palavra.
class CornerButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color color;

  const CornerButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = ChatColors.text,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final c = enabled ? color : ChatColors.muted.withValues(alpha: 0.35);
    return SizedBox(
      width: 76,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: Colors.white.withValues(alpha: enabled ? 0.07 : 0.03),
            shape: CircleBorder(
              side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox.square(
                dimension: 52,
                child: Icon(icon, color: c, size: 26),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              color: c,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

/// Entrada suave de um balão novo: surge do lado de quem fala, subindo um
/// pouco. Balões que já estavam na tela (ou que voltam ao rolar) não animam.
class _Entrance extends StatefulWidget {
  final bool animate;
  final bool fromRight;
  final Widget child;
  const _Entrance({
    super.key,
    required this.animate,
    required this.fromRight,
    required this.child,
  });

  @override
  State<_Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<_Entrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) {
      _controller.forward();
    } else {
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      child: widget.child,
      builder: (context, child) {
        final t = _curve.value;
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(
              (1 - t) * (widget.fromRight ? 28 : -28),
              (1 - t) * 10,
            ),
            child: Transform.scale(
              scale: 0.96 + 0.04 * t,
              alignment: widget.fromRight
                  ? Alignment.bottomRight
                  : Alignment.bottomLeft,
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// Aviso curto acima da barra (pausa, intervalo, erros): uma pílula na cor do
/// estado, que aparece e some suavemente.
class StatusPill extends StatelessWidget {
  final String? text;
  final Color color;
  const StatusPill({super.key, required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    final text = this.text;
    return AnimatedSize(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
      alignment: Alignment.bottomCenter,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: text == null
            ? const SizedBox(key: ValueKey('none'), width: double.infinity)
            : Padding(
                key: ValueKey(text),
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(Radii.pill),
                      border: Border.all(color: color.withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            text,
                            style: AppText.caption.copyWith(
                              color: ChatColors.text,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// Lista da conversa ancorada embaixo, como nos mensageiros: a lista é
/// invertida (o fim é a posição 0, sempre exata) e volta ao fim a cada
/// mudança — balão novo ou os três pontos aparecendo e sumindo.
class _ChatList extends StatefulWidget {
  final List<ChatMessage> messages; // em ordem: o mais antigo primeiro
  final ChatActivity activity;
  final ScrollController? controller;
  final bool hideAiText;
  // Aula pausada: tocar numa fala da IA mostra a tradução.
  final bool translatable;
  final Future<String?> Function(String text)? onTranslate;
  const _ChatList({
    required this.messages,
    required this.activity,
    this.controller,
    this.hideAiText = false,
    this.translatable = false,
    this.onTranslate,
  });

  @override
  State<_ChatList> createState() => _ChatListState();
}

class _ChatListState extends State<_ChatList> {
  final ScrollController _own = ScrollController();
  ScrollController get _controller => widget.controller ?? _own;
  int _lastCount = 0;
  ChatActivity _lastActivity = ChatActivity.none;
  // Balões que já apareceram: só os novos entram com animação.
  late final Set<int> _seen = {
    for (var i = 0; i < widget.messages.length; i++) i,
  };
  // Falas da IA que o aluno tocou para ver (modo só áudio).
  final Set<int> _revealed = {};
  // Frases do aluno com a dica aberta (toque na frase de atenção).
  final Set<int> _openMarks = {};
  // Traduções pedidas, por posição da fala. Ficam guardadas: tocar de novo
  // só mostra ou esconde, sem nova chamada.
  final Map<int, _Translation> _translations = {};

  Future<void> _toggleTranslation(int i, ChatMessage m) async {
    final current = _translations[i];
    if (current != null && !current.failed) {
      setState(() => current.visible = !current.visible);
      return;
    }
    final translate = widget.onTranslate;
    if (translate == null) return;
    final entry = _translations[i] = _Translation();
    setState(() {});
    String? result;
    try {
      result = await translate(displayText(m.text));
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      entry.loading = false;
      entry.text = result;
      entry.failed = result == null;
    });
  }

  @override
  void initState() {
    super.initState();
    _lastCount = widget.messages.length;
    _lastActivity = widget.activity;
  }

  @override
  void didUpdateWidget(_ChatList old) {
    super.didUpdateWidget(old);
    // A conversa foi apagada (ex.: fase nova no exercício): o que estava
    // guardado por posição (balões vistos, dicas abertas, traduções) era dos
    // balões antigos.
    if (widget.messages.length < _lastCount) {
      _seen.clear();
      _revealed.clear();
      _openMarks.clear();
      _translations.clear();
    }
    if (widget.messages.length != _lastCount ||
        widget.activity != _lastActivity) {
      _lastCount = widget.messages.length;
      _lastActivity = widget.activity;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _controller;
        if (!mounted || !c.hasClients || c.offset == 0) return;
        c.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      });
    }
  }

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  // Frases do aluno avaliadas: o ícone ao lado e, na de atenção, o toque que
  // mostra (ou esconde) o que melhorar logo abaixo.
  Widget _markedUserBubble(int i, ChatMessage m, Widget bubble) {
    final mark = m.mark!;
    final open = _openMarks.contains(i);
    final note = m.markNote;
    final tappable = mark == SpeechMark.attention && note != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: tappable
              ? () => setState(
                  () => open ? _openMarks.remove(i) : _openMarks.add(i))
              : null,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: bubble),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SpeechMarkIcon(mark),
              ),
            ],
          ),
        ),
        if (tappable && open)
          Padding(
            padding: const EdgeInsets.only(top: 4, right: 30),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Color.alphaBlend(
                      speechMarkColor(mark).withValues(alpha: 0.12),
                      ChatColors.aiBubble),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: speechMarkColor(mark).withValues(alpha: 0.5)),
                ),
                child: Text(note,
                    style: AppText.body.copyWith(fontSize: 14, height: 1.35)),
              ),
            ),
          ),
      ],
    );
  }

  // O balão da conversa; com a aula pausada, as falas da IA ganham o toque
  // que mostra a tradução logo abaixo.
  Widget _withTranslation(int i, ChatMessage m) {
    final messages = widget.messages;
    final hidden = widget.hideAiText && !_revealed.contains(i);
    final bubble = ChatBubble(
      message: m,
      hidden: hidden,
      onReveal: () => setState(() => _revealed.add(i)),
      spaced:
          i == 0 ||
          messages[i - 1].fromUser != m.fromUser ||
          messages[i - 1].kind == ChatKind.system,
    );
    if (m.kind == ChatKind.user && m.mark != null) {
      return _markedUserBubble(i, m, bubble);
    }
    final canTranslate =
        widget.translatable &&
        widget.onTranslate != null &&
        m.kind == ChatKind.ai &&
        !hidden;
    if (!canTranslate) return bubble;
    final entry = _translations[i];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _toggleTranslation(i, m),
          child: bubble,
        ),
        if (entry != null && entry.visible)
          _BubbleFrame(
            user: false,
            accent: ChatColors.help,
            spaced: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Tradução',
                  style: AppText.label.copyWith(
                    color: ChatColors.help,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  entry.loading
                      ? 'Traduzindo...'
                      : entry.failed
                      ? 'Não foi possível traduzir. Toque na fala para tentar de novo.'
                      : entry.text!,
                  style: _bodyStyle.copyWith(
                    color: entry.loading || entry.failed
                        ? ChatColors.muted
                        : null,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
  @override
  Widget build(BuildContext context) {
    final messages = widget.messages;
    final typingUser = widget.activity == ChatActivity.userSpeaking;
    final hasTyping = widget.activity != ChatActivity.none;
    final count = messages.length + (hasTyping ? 1 : 0);

    return ListView.builder(
      controller: _controller,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      itemCount: count,
      // Mantém cada balão com o seu estado quando a lista cresce.
      findChildIndexCallback: (key) {
        if (key is ValueKey<int>) return count - 1 - key.value;
        return null;
      },
      itemBuilder: (context, r) {
        final i = count - 1 - r; // posição na ordem da conversa
        if (i == messages.length) {
          // Três pontos: a IA pensando ou o aluno falando.
          return _Entrance(
            key: ValueKey(typingUser ? 'typing-user' : 'typing-ai'),
            animate: true,
            fromRight: typingUser,
            child: typingUser
                ? const TypingBubble(user: true, color: ChatColors.listening)
                : const TypingBubble(user: false, color: ChatColors.processing),
          );
        }
        final m = messages[i];
        final fresh = !_seen.contains(i);
        if (fresh) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _seen.add(i));
        }
        return _Entrance(
          key: ValueKey<int>(i),
          animate: fresh,
          fromRight: m.fromUser,
          child: _withTranslation(i, m),
        );
      },
    );
  }
}

/// Estado da tradução de uma fala.
class _Translation {
  bool loading = true;
  bool failed = false;
  bool visible = true;
  String? text;
}

/// A tela da aula: cabeçalho, conversa e a barra com o círculo da IA.
class ChatLayout extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<ChatMessage> messages;
  final ScrollController? controller;
  final ChatActivity activity;
  final Color color; // cor do estado da aula
  final ({double energy, double pulse}) motion; // agitação do círculo
  final double? progress; // anel do intervalo
  final VoidCallback? onOrbTap;
  final ValueListenable<double>? level; // volume da voz, para pulsar
  final String? note; // aviso curto acima da barra
  final Widget? placeholder; // no lugar da conversa (ex.: sem microfone)
  final Widget? debugPanel;
  // Painel fixo entre o cabeçalho e a conversa (ex.: o progresso do
  // exercício de repetir frases).
  final Widget? topPanel;
  // Botões grandes acima de Pausar e Encerrar (ex.: "Ouvir de novo" e
  // "Pular" no exercício de repetir). Em tela larga, no painel lateral.
  final Widget? actionBar;
  // Modo só áudio: esconde o texto da fala da IA (toque no balão para ver).
  final bool hideAiText;
  // Aula pausada: tocar numa fala da IA mostra a tradução em português.
  final bool translatable;
  final Future<String?> Function(String text)? onTranslate;
  // Botões do canto direito do cabeçalho.
  final List<Widget> headerActions;
  final Widget leftButton;
  final Widget rightButton;

  const ChatLayout({
    super.key,
    required this.title,
    required this.messages,
    required this.color,
    required this.leftButton,
    required this.rightButton,
    this.subtitle,
    this.controller,
    this.activity = ChatActivity.none,
    this.motion = (energy: 0.5, pulse: 0.0),
    this.progress,
    this.onOrbTap,
    this.level,
    this.note,
    this.placeholder,
    this.debugPanel,
    this.topPanel,
    this.actionBar,
    this.hideAiText = false,
    this.translatable = false,
    this.onTranslate,
    this.headerActions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final layout = DecoratedBox(
      decoration: const BoxDecoration(gradient: AppColors.screenGradient),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Tablet deitado ou monitor: a conversa fica à esquerda e o
              // círculo da IA com os botões, num painel ao lado.
              if (Layout.isWide(constraints.maxWidth)) {
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: Layout.wideMaxWidth,
                    ),
                    child: Row(
                      children: [
                        Expanded(child: _chatColumn(context, controls: false)),
                        SizedBox(width: 360, child: _sidePanel()),
                      ],
                    ),
                  ),
                );
              }
              // Celular ou tablet em pé: uma coluna, com os controles embaixo.
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: _chatColumn(context, controls: true),
                ),
              );
            },
          ),
        ),
      ),
    );
    return Stack(
      children: [
        layout,
        // O contorno de luz fica dentro da área útil: sem o SafeArea, ele era
        // desenhado por cima da barra de notificações do aparelho.
        Positioned.fill(
          child: SafeArea(
            child: ScreenGlow(
              color: color,
              energy: motion.energy,
              pulse: motion.pulse,
              level: level,
            ),
          ),
        ),
      ],
    );
  }

  Widget _orb({double size = 68}) => AiOrb(
    color: color,
    energy: motion.energy,
    pulse: motion.pulse,
    level: level,
    progress: progress,
    size: size,
    onTap: onOrbTap,
  );

  // Cabeçalho, conversa e aviso; com [controls], também a barra de baixo.
  Widget _chatColumn(BuildContext context, {required bool controls}) {
    return Column(
      children: [
        // Cabeçalho: voltar, idioma, nível e tema.
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 16, 8),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(
                  Icons.arrow_back_rounded,
                  color: ChatColors.text,
                ),
                tooltip: 'Voltar',
                onPressed: () => Navigator.maybePop(context),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppText.title.copyWith(fontSize: 18)),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption,
                      ),
                  ],
                ),
              ),
              ...headerActions,
            ],
          ),
        ),
        ?debugPanel,
        ?topPanel,
        Expanded(
          child:
              placeholder ??
              // Balões somem aos poucos nas bordas, sem corte seco.
              ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (rect) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.black,
                    Colors.black,
                    Colors.transparent,
                  ],
                  stops: [0.0, 0.04, 0.93, 1.0],
                ).createShader(rect),
                child: _ChatList(
                  messages: messages,
                  activity: activity,
                  controller: controller,
                  hideAiText: hideAiText,
                  translatable: translatable,
                  onTranslate: onTranslate,
                ),
              ),
        ),
        StatusPill(text: note, color: color),
        if (controls && actionBar != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
            child: actionBar,
          ),
        if (controls)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [leftButton, _orb(), rightButton],
            ),
          ),
      ],
    );
  }

  // Painel lateral (telas largas): o círculo da IA, grande, e os botões.
  Widget _sidePanel() {
    return Padding(
      padding: const EdgeInsets.all(Space.xl),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _orb(size: 128),
          const SizedBox(height: Space.xl),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              leftButton,
              const SizedBox(width: Space.xl),
              rightButton,
            ],
          ),
          if (actionBar != null) ...[
            const SizedBox(height: Space.xl),
            actionBar!,
          ],
        ],
      ),
    );
  }
}
