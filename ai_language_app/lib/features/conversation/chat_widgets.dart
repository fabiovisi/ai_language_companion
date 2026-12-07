// Tela da aula no formato de mensageiro: balões do aluno à direita e da IA à
// esquerda, e o "círculo" da IA no centro da barra inferior. O estado da aula
// é mostrado por cores (ver stateColor), não por ícones.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;

import '../../core/services/speech_segments.dart';
import '../../domain/session/lesson_summary.dart';
import '../../domain/session/session_state.dart';

/// Cores da tela da aula (tema escuro).
abstract final class ChatColors {
  static const backgroundTop = Color(0xFF111827);
  static const background = Color(0xFF080C14);
  static const aiBubble = Color(0xFF1A2230);
  static const aiBorder = Color(0x14FFFFFF);
  static const userBubbleA = Color(0xFF3B47C4);
  static const userBubbleB = Color(0xFF5B3FC4);
  static const panel = Color(0xFF121826);
  static const text = Color(0xFFEDEFF5);
  static const muted = Color(0xFF8A93A6);
  static const target = Color(0xFF8FD8FF); // palavras no idioma da aula

  // Estados da aula.
  static const listening = Color(0xFF2DD4BF); // verde-água
  static const speaking = Color(0xFF8B7CFF); // azul-violeta
  static const processing = Color(0xFFFFB547); // âmbar
  static const correction = Color(0xFFFF8A4C); // laranja
  static const paused = Color(0xFF7D8599); // cinza
  static const interval = Color(0xFF5FA8FF); // azul suave
  static const error = Color(0xFFFF5C6C); // vermelho
  static const help = Color(0xFF5FA8FF);
  static const summary = Color(0xFFC08BFF);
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
    SessionState.reconnecting =>
      ChatColors.error,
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
}

/// Uma mensagem da conversa.
class ChatMessage {
  final ChatKind kind;
  final String text; // com as chaves do marcador de idioma, se houver
  final String? sentence; // ajuda: a frase sobre a qual o aluno perguntou
  final String? hint; // correção: o que fazer agora
  final LessonSummary? summary;

  const ChatMessage(this.kind, this.text,
      {this.sentence, this.hint, this.summary});

  bool get fromUser => kind == ChatKind.user || kind == ChatKind.command;

  bool sameAs(ChatMessage other) => kind == other.kind && text == other.text;
}

/// Quem está "digitando": a IA processando, ou o aluno falando.
enum ChatActivity { none, aiThinking, userSpeaking }

const _bodyStyle =
    TextStyle(fontSize: 16.5, color: ChatColors.text, height: 1.38);

/// Balão de uma mensagem.
class ChatBubble extends StatelessWidget {
  final ChatMessage message;
  // Primeira fala de uma sequência do mesmo lado: mais espaço acima.
  final bool spaced;
  const ChatBubble({super.key, required this.message, this.spaced = true});

  @override
  Widget build(BuildContext context) {
    final m = message;
    if (m.kind == ChatKind.system) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Center(
          child: Text(m.text,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 13, color: ChatColors.muted, letterSpacing: 0.2)),
        ),
      );
    }

    final (accent, label) = switch (m.kind) {
      ChatKind.help => (ChatColors.help, 'Ajuda'),
      ChatKind.correction => (ChatColors.correction, 'Correção'),
      ChatKind.summary => (ChatColors.summary, 'Resumo da aula'),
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
            Text(label.toUpperCase(),
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.1,
                    color: accent)),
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
        return Text(m.text,
            style: _bodyStyle.copyWith(
                fontStyle: FontStyle.italic,
                color: ChatColors.text.withValues(alpha: 0.85)));
      case ChatKind.help:
        return _HelpContent(message: m);
      case ChatKind.correction:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            TargetText(m.text, style: _bodyStyle),
            if (m.hint != null) ...[
              const SizedBox(height: 8),
              Text(m.hint!,
                  style: const TextStyle(fontSize: 13, color: ChatColors.muted)),
            ],
          ],
        );
      case ChatKind.summary:
        return _SummaryContent(summary: m.summary!);
      default:
        return Text(displayText(m.text), style: _bodyStyle);
    }
  }
}

/// Moldura do balão: cor, cantos e largura máxima.
class _BubbleFrame extends StatelessWidget {
  final bool user;
  final Color? accent;
  final bool spaced; // primeira fala de uma sequência: mais espaço acima
  final Widget child;
  const _BubbleFrame(
      {required this.user, required this.child, this.accent, this.spaced = true});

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
              gradient: user
                  ? const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [ChatColors.userBubbleA, ChatColors.userBubbleB])
                  : null,
              color: user
                  ? null
                  : accent == null
                      ? ChatColors.aiBubble
                      : Color.alphaBlend(
                          accent.withValues(alpha: 0.10), ChatColors.aiBubble),
              borderRadius: radius,
              border: user
                  ? null
                  : Border.all(
                      color: accent?.withValues(alpha: 0.45) ??
                          ChatColors.aiBorder),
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
      vsync: this, duration: const Duration(milliseconds: 1200))
    ..repeat();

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
                      alpha: 0.35 +
                          0.65 *
                              (0.5 +
                                  0.5 *
                                      math.sin((_controller.value - i * 0.18) *
                                          2 *
                                          math.pi))),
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
      segments.add(TextSpan(
        text: match.group(1),
        style: const TextStyle(
            color: ChatColors.target, fontWeight: FontWeight.w600),
      ));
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
                      width: 3)),
            ),
            child: Text.rich(
              TextSpan(
                style: const TextStyle(
                    fontSize: 14.5,
                    fontStyle: FontStyle.italic,
                    color: ChatColors.muted,
                    height: 1.35),
                children: [
                  for (final part in highlightWords(
                      displayText(sentence), targetWords(message.text)))
                    TextSpan(
                      text: part.text,
                      style: part.highlight
                          ? const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontStyle: FontStyle.normal,
                              color: ChatColors.target)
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

class _SummaryContent extends StatelessWidget {
  final LessonSummary summary;
  const _SummaryContent({required this.summary});

  @override
  Widget build(BuildContext context) {
    const label = TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.0,
        color: ChatColors.muted);
    const body = TextStyle(fontSize: 15.5, color: ChatColors.text, height: 1.4);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
            '${summary.durationLabel} de prática · ${summary.answers} '
            '${summary.answers == 1 ? 'fala' : 'falas'}',
            style: const TextStyle(fontSize: 15, color: ChatColors.text)),
        const SizedBox(height: 12),
        const Text('PARA REVISAR', style: label),
        const SizedBox(height: 4),
        if (summary.corrections.isEmpty)
          const Text('Nenhuma correção hoje.',
              style: TextStyle(fontSize: 15, color: ChatColors.muted))
        else
          for (final c in summary.corrections) Text('• $c', style: body),
        if (summary.words.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text('PALAVRAS NOVAS', style: label),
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
      SessionState.preparing =>
        (energy: 0.55, pulse: 1.0),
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
  final double? progress;
  final double size;
  final VoidCallback? onTap;

  const AiOrb({
    super.key,
    required this.color,
    this.energy = 0.5,
    this.pulse = 0,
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
    _time += dt * (0.35 + 0.9 * _energy);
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
    final energy = s._energy;
    final color = s._color;
    final base = s.widget.size / 2;
    // Respiração lenta e, ao processar, uma batida mais rápida.
    final breath = 1 +
        0.04 * math.sin(t * 1.3) +
        0.07 * s._pulse * math.max(0, math.sin(t * 6.0));
    final r = base * breath;

    // Brilho em volta, que se dissolve no fundo.
    canvas.drawCircle(
      c,
      r * 1.85,
      Paint()
        ..shader = RadialGradient(colors: [
          color.withValues(alpha: 0.30 + 0.15 * energy),
          color.withValues(alpha: 0.0),
        ]).createShader(Rect.fromCircle(center: c, radius: r * 1.85)),
    );

    // Camadas que mudam de forma e se somam na luz (como no Siri).
    final layerPaint = Paint()..blendMode = BlendMode.screen;
    for (final l in _layers) {
      // Cada camada vaga um pouco em volta do centro: o contorno muda.
      final drift = r * (0.05 + 0.07 * energy);
      final center = c +
          Offset(math.cos(t * 0.53 + l.phase), math.sin(t * 0.61 + l.phase)) *
              drift;
      final path = _blob(center, r * l.scale, t, l.phase, l.spin, energy);
      final layerColor = _shift(color, l.hue);
      layerPaint.shader = RadialGradient(
        center: Alignment(0.25 * math.cos(t * 0.7 + l.phase),
            0.25 * math.sin(t * 0.9 + l.phase)),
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
        ..shader = RadialGradient(colors: [
          Colors.white.withValues(alpha: 0.22 + 0.2 * energy),
          _shift(color, 0, light: 0.3).withValues(alpha: 0.0),
        ]).createShader(Rect.fromCircle(center: c, radius: core)),
    );
  }

  // Forma orgânica: um círculo cujo raio ondula com várias frequências.
  Path _blob(Offset c, double r, double t, double phase, double spin,
      double energy) {
    const points = 72;
    final amp = 0.03 + 0.11 * energy;
    final path = Path();
    for (var i = 0; i <= points; i++) {
      final a = i / points * 2 * math.pi;
      final wobble = math.sin(2 * a + t * 1.1 + phase) * 0.5 +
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

  const ScreenGlow(
      {super.key, required this.color, this.energy = 0.5, this.pulse = 0});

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
      _time += dt * (0.4 + 0.8 * _energy);
      _frame.value++;
    })
      ..start();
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
    final energy = s._energy;
    final color = s._color;
    // Intensidade: respira devagar; ao processar, bate mais rápido.
    final strength = (0.45 + 0.55 * energy) *
        (0.85 +
            0.15 * math.sin(t * 1.4) +
            0.25 * s._pulse * math.max(0, math.sin(t * 6.0)));

    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
        rect.deflate(1.5), const Radius.circular(28));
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
            Colors.white.withValues(alpha: a(0.85)), BlendMode.modulate)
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
            Colors.white.withValues(alpha: a(0.9)), BlendMode.modulate),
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
                side: BorderSide(color: Colors.white.withValues(alpha: 0.08))),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox.square(
                  dimension: 52, child: Icon(icon, color: c, size: 26)),
            ),
          ),
          const SizedBox(height: 6),
          Text(label,
              style: TextStyle(
                  fontSize: 12.5, color: c, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

/// Lista da conversa ancorada embaixo, como nos mensageiros: a lista é
/// invertida (o fim é a posição 0, sempre exata) e volta ao fim a cada
/// mudança — balão novo ou os três pontos aparecendo e sumindo.
class _ChatList extends StatefulWidget {
  final List<Widget> items; // em ordem: o mais antigo primeiro
  final ChatActivity activity;
  final ScrollController? controller;
  const _ChatList(
      {required this.items, required this.activity, this.controller});

  @override
  State<_ChatList> createState() => _ChatListState();
}

class _ChatListState extends State<_ChatList> {
  final ScrollController _own = ScrollController();
  ScrollController get _controller => widget.controller ?? _own;
  int _lastCount = 0;
  ChatActivity _lastActivity = ChatActivity.none;

  @override
  void didUpdateWidget(_ChatList old) {
    super.didUpdateWidget(old);
    if (widget.items.length != _lastCount ||
        widget.activity != _lastActivity) {
      _lastCount = widget.items.length;
      _lastActivity = widget.activity;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _controller;
        if (!mounted || !c.hasClients || c.offset == 0) return;
        c.animateTo(0,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut);
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _lastCount = widget.items.length;
    _lastActivity = widget.activity;
  }

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    return ListView.builder(
      controller: _controller,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      itemCount: items.length,
      itemBuilder: (context, i) => items[items.length - 1 - i],
    );
  }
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
  final String? note; // aviso curto acima da barra
  final Widget? placeholder; // no lugar da conversa (ex.: sem microfone)
  final Widget? debugPanel;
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
    this.note,
    this.placeholder,
    this.debugPanel,
  });

  @override
  Widget build(BuildContext context) {
    final typing = switch (activity) {
      ChatActivity.aiThinking =>
        TypingBubble(user: false, color: ChatColors.processing),
      ChatActivity.userSpeaking =>
        TypingBubble(user: true, color: ChatColors.listening),
      ChatActivity.none => null,
    };
    final items = [
      for (var i = 0; i < messages.length; i++)
        ChatBubble(
          message: messages[i],
          spaced: i == 0 ||
              messages[i - 1].fromUser != messages[i].fromUser ||
              messages[i - 1].kind == ChatKind.system,
        ),
      ?typing,
    ];

    final layout = DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [ChatColors.backgroundTop, ChatColors.background],
        ),
      ),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          foregroundColor: ChatColors.text,
          elevation: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: ChatColors.text)),
              if (subtitle != null)
                Text(subtitle!,
                    style:
                        const TextStyle(fontSize: 13, color: ChatColors.muted)),
            ],
          ),
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              // Tablet: a conversa não se espalha pela tela inteira.
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                children: [
                  ?debugPanel,
                  Expanded(
                    child: placeholder ??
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
                            items: items,
                            activity: activity,
                            controller: controller,
                          ),
                        ),
                  ),
                  if (note != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
                      child: Text(note!,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: color)),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        leftButton,
                        AiOrb(
                          color: color,
                          energy: motion.energy,
                          pulse: motion.pulse,
                          progress: progress,
                          onTap: onOrbTap,
                        ),
                        rightButton,
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    // Tema escuro só na tela da aula.
    return Theme(
      data: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: ChatColors.speaking,
      ),
      child: Stack(
        children: [
          layout,
          Positioned.fill(
            child: ScreenGlow(
                color: color, energy: motion.energy, pulse: motion.pulse),
          ),
        ],
      ),
    );
  }
}
