import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';

/// The opening of GymFeed, laid over the whole app.
///
/// A green line draws the edge of the logo, the logo fills with white and the
/// tagline appears. Then the logo flies past the eye and the app is behind it.
/// If the app is not ready by then, the line keeps circling the logo.
class AnimatedSplash extends StatefulWidget {
  const AnimatedSplash({
    super.key,
    required this.child,
    required this.app,
    required this.loading,
  });

  /// Drawing the logo and showing the tagline.
  static const intro = Duration(milliseconds: 1500);

  /// Flying through the logo into the app.
  static const exit = Duration(milliseconds: 450);

  final Widget child;

  /// Tells when [loading] may have changed.
  final Listenable app;
  final bool Function() loading;

  @override
  State<AnimatedSplash> createState() => _AnimatedSplashState();
}

class _AnimatedSplashState extends State<AnimatedSplash>
    with TickerProviderStateMixin {
  late final _intro = AnimationController(
    vsync: this,
    duration: AnimatedSplash.intro,
  );
  late final _wait = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  late final _exit = AnimationController(
    vsync: this,
    duration: AnimatedSplash.exit,
  );
  bool _done = false;

  @override
  void initState() {
    super.initState();
    widget.app.addListener(_next);
    _exit.addStatusListener((status) {
      if (status != AnimationStatus.completed) return;
      _wait.stop();
      setState(() => _done = true);
    });
    _intro
      ..addStatusListener((_) => _next())
      ..forward();
  }

  void _next() {
    if (!mounted || !_intro.isCompleted || _exit.value > 0) return;
    if (widget.loading()) {
      if (!_wait.isAnimating) _wait.repeat();
    } else if (!_exit.isAnimating) {
      _exit.forward();
    }
  }

  @override
  void dispose() {
    widget.app.removeListener(_next);
    _intro.dispose();
    _wait.dispose();
    _exit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        // The same place in the tree afterwards, so that the app is not
        // started again when the opening is taken away.
        AnimatedBuilder(
          animation: _exit,
          builder: (context, child) => Transform.scale(
            scale: _done || still
                ? 1
                : ui.lerpDouble(0.9, 1, Curves.easeOut.transform(_exit.value))!,
            child: child,
          ),
          child: widget.child,
        ),
        if (!_done)
          // Nothing can be pressed before it is seen.
          AbsorbPointer(
            child: AnimatedBuilder(
              animation: Listenable.merge([_intro, _wait, _exit]),
              builder: (context, _) => _opening(context, still),
            ),
          ),
      ],
    );
  }

  Widget _opening(BuildContext context, bool still) {
    final theme = FlutterFlowTheme.of(context);
    final out = _exit.value;
    final words = _part(_intro.value, 0.63, 0.80) * (1 - _part(out, 0, 0.3));
    return Stack(
      fit: StackFit.expand,
      children: [
        CustomPaint(
          painter: OpeningPainter(
            intro: still ? 1 : _intro.value,
            circle: _wait.isAnimating && !still ? _wait.value : null,
            exit: out,
            flies: !still,
            line: theme.primary,
            background: theme.secondary,
          ),
        ),
        Align(
          alignment: Alignment.center,
          child: FractionalTranslation(
            translation: const Offset(0, 0.5),
            child: Padding(
              padding: const EdgeInsets.only(top: 88),
              child: SizedBox(
                // Two even lines in both languages.
                width:
                    Localizations.maybeLocaleOf(context)?.languageCode == 'sr'
                    ? 250
                    : 205,
                child: Text(
                  context.uiText('Where Fitness Meets Community'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    color: Colors.white.withValues(
                      alpha: still ? 1 - out : words,
                    ),
                    fontSize: 20,
                    height: 1.4,
                    letterSpacing: 0.3,
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// How far [t] is from [start] to [end], slowing down at the end.
double _part(double t, double start, double end) => Curves.easeOutCubic
    .transform(((t - start) / (end - start)).clamp(0.0, 1.0));

/// Draws the logo in the middle of the screen, as large and as dark as the
/// phone's own start screen shows it before the app runs.
class OpeningPainter extends CustomPainter {
  const OpeningPainter({
    required this.intro,
    required this.exit,
    required this.line,
    required this.background,
    this.circle,
    this.flies = true,
  });

  final double intro;

  /// Where the line is on its way around while the app loads.
  final double? circle;
  final double exit;
  final bool flies;
  final Color line;
  final Color background;

  /// The logo is drawn in a square of 1024, which is this large on the screen.
  static const _scale = 0.26;
  static const _middle = Offset(512, 512);

  /// The empty part of the G, through which the app appears.
  static const _opening = Offset(432, 478);

  /// Also in launch_logo.xml and LaunchImage.png.
  static const resting = Color(0xFF262626);

  static final List<Path> _pieces = [
    for (final points in const [
      [Offset(368, 265), Offset(654, 265), Offset(576, 400), Offset(291, 400)],
      [
        Offset(576, 400),
        Offset(733, 400),
        Offset(797, 512),
        Offset(719, 648),
        Offset(657, 543),
        Offset(494, 543),
      ],
      [Offset(433, 648), Offset(718, 648), Offset(655, 760), Offset(369, 760)],
      [Offset(291, 400), Offset(433, 648), Offset(304, 648), Offset(226, 512)],
    ])
      Path()..addPolygon(points, true),
  ];
  static final Path _logo = _pieces.fold(
    Path(),
    (all, piece) => all..addPath(piece, Offset.zero),
  );
  static final List<ui.PathMetric> _edges = [
    for (final piece in _pieces) ...piece.computeMetrics(),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    // The app shows through before the logo has gone.
    final shown = flies ? ((exit - 0.35) / 0.6).clamp(0.0, 1.0) : exit;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = background.withValues(alpha: 1 - shown),
    );

    final milliseconds = intro * AnimatedSplash.intro.inMilliseconds;
    double at(double start, double end) =>
        ((milliseconds - start) / (end - start)).clamp(0.0, 1.0);
    final drawn = Curves.easeInOutQuad.transform(at(50, 850));
    final filled = Curves.easeOutCubic.transform(at(750, 1050));
    final beat = 1 + 0.07 * math.sin(math.pi * at(800, 1100));
    final lineLeft = 1 - at(950, 1300);
    final logoLeft = flies
        ? 1 - ((exit - 0.6) / 0.4).clamp(0.0, 1.0)
        : 1 - exit;

    final growth = flies ? math.pow(34, math.pow(exit, 2.6)).toDouble() : 1.0;
    final aim = Offset.lerp(
      _middle,
      _opening,
      flies ? (exit * 1.6).clamp(0.0, 1.0) * (1 - 1 / growth) : 0,
    )!;
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(_scale * beat * growth)
      ..translate(-aim.dx, -aim.dy)
      ..drawPath(
        _logo,
        Paint()
          ..color = Color.lerp(
            resting,
            Colors.white,
            filled,
          )!.withValues(alpha: logoLeft),
      );

    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 13
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (drawn > 0 && lineLeft > 0) {
      edge.color = line.withValues(alpha: lineLeft * logoLeft);
      for (final piece in _edges) {
        canvas.drawPath(piece.extractPath(0, piece.length * drawn), edge);
      }
    }
    final circle = this.circle;
    if (circle != null && exit < 1) {
      edge.color = line.withValues(alpha: 1 - exit);
      for (final piece in _edges) {
        final start = piece.length * circle, end = start + piece.length * 0.3;
        canvas.drawPath(piece.extractPath(start, end), edge);
        if (end > piece.length) {
          canvas.drawPath(piece.extractPath(0, end - piece.length), edge);
        }
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(OpeningPainter old) =>
      old.intro != intro ||
      old.circle != circle ||
      old.exit != exit ||
      old.flies != flies;
}
