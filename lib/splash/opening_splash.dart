import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

/// Drop-in replacement. Usage (unchanged):
///   home: OpeningSplash(next: StartupGate(startup: widget.startup)),
///
/// Assets needed:
///   assets/animations/gvm_butterfly.json
///   assets/images/logo.png
///
/// pubspec.yaml:
///   dependencies:
///     lottie: ^3.1.0
///   flutter:
///     assets:
///       - assets/animations/
///       - assets/images/

class OpeningSplash extends StatefulWidget {
  final Widget next;
  const OpeningSplash({super.key, required this.next});

  @override
  State<OpeningSplash> createState() => _OpeningSplashState();
}

class _OpeningSplashState extends State<OpeningSplash>
    with TickerProviderStateMixin {
  // ONE master controller: 0.0 → 1.0 over 5.5s
  // Timeline (each value is the master progress):
  //   0.00 → 0.35  caterpillar crawls in
  //   0.28 → 0.65  caterpillar morphs into cocoon  (overlap = smooth crossover)
  //   0.62 → 0.72  burst flash
  //   0.68 → 0.88  lottie butterfly (short & snappy)
  //   0.84 → 1.00  logo fade in
  late final AnimationController _master;

  // Caterpillar
  late final Animation<double> _catX; // crawl position
  late final Animation<double> _catWiggle; // leg wiggle
  late final Animation<double> _catAlpha; // fade out during morph

  // morph 0=caterpillar shape, 1=cocoon shape
  late final Animation<double> _morphT;

  // Burst
  late final Animation<double> _burstAlpha;
  late final Animation<double> _burstScale;

  // Lottie
  late final AnimationController _lottieCtrl;
  late final Animation<double> _lottieAlpha;
  bool _lottieReady = false;
  bool _lottieStarted = false;

  // Logo
  late final Animation<double> _logoAlpha;
  late final Animation<double> _logoScale;

  static const _bg = Color(0xFFE8ECFA);
  static const _total = Duration(milliseconds: 2400);

  CurvedAnimation _interval(
    double begin,
    double end, [
    Curve curve = Curves.easeInOut,
  ]) => CurvedAnimation(
    parent: _master,
    curve: Interval(begin, end, curve: curve),
  );

  @override
  void initState() {
    super.initState();

    _master = AnimationController(vsync: this, duration: _total);
    _lottieCtrl = AnimationController(vsync: this);

    // ── Caterpillar ───────────────────────────────────────────────────────────
    // Caterpillar crawls in over first 38% (~2.7s) — nice and leisurely
    _catX = Tween<double>(
      begin: -0.60,
      end: 0.0,
    ).animate(_interval(0.0, 0.38, Curves.easeInOut));

    _catWiggle = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(_interval(0.0, 0.38, Curves.linear));

    // Alpha: stays full until morph is well underway, then fades smoothly
    _catAlpha = TweenSequence<double>([
      TweenSequenceItem(tween: ConstantTween(1.0), weight: 52),
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 48),
    ]).animate(_interval(0.0, 0.62, Curves.easeInOut));

    // ── Morph ─────────────────────────────────────────────────────────────────
    // Starts at 0.30 while caterpillar is still moving → smooth overlap
    _morphT = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(_interval(0.30, 0.62, Curves.easeInOut));

    // ── Burst: cocoon explodes with flash ─────────────────────────────────────
    _burstAlpha = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 18),
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 82),
    ]).animate(_interval(0.62, 0.69, Curves.easeOut));

    _burstScale = Tween<double>(
      begin: 0.05,
      end: 3.5,
    ).animate(_interval(0.62, 0.69, Curves.easeOut));

    // ── Lottie butterfly ──────────────────────────────────────────────────────
    // Fades IN slowly from 0.63 (overlaps with burst end = cocoon→butterfly crossfade)
    // Stays visible until 0.96, fades out by 0.99
    _lottieAlpha = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(begin: 0.0, end: 1.0),
        weight: 12,
      ), // slow fade in
      TweenSequenceItem(tween: ConstantTween(1.0), weight: 78), // hold
      TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 0.0),
        weight: 10,
      ), // fade out
    ]).animate(_interval(0.63, 0.97, Curves.easeInOut));

    // ── Logo: fades in while butterfly is still fading out ────────────────────
    _logoAlpha = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(_interval(0.88, 0.99, Curves.easeOut));

    _logoScale = Tween<double>(
      begin: 0.88,
      end: 1.0,
    ).animate(_interval(0.88, 0.99, Curves.easeOut));

    // ── Listen for lottie trigger & end ──────────────────────────────────────
    _master.addListener(() {
      // Start lottie when master hits 0.68 and it's ready
      if (_master.value >= 0.63 && !_lottieStarted && _lottieReady) {
        _lottieStarted = true;
        _lottieCtrl.forward();
      }
    });

    _master.addStatusListener((status) async {
      if (status == AnimationStatus.completed) {
        if (mounted) {
          Navigator.of(context).pushReplacement(
            PageRouteBuilder(
              pageBuilder: (_, _, _) => widget.next,
              transitionDuration: const Duration(milliseconds: 180),
              transitionsBuilder: (_, anim, _, child) => FadeTransition(
                opacity: CurvedAnimation(parent: anim, curve: Curves.easeInOut),
                child: child,
              ),
            ),
          );
        }
      }
    });

    _master.forward();
  }

  @override
  void dispose() {
    _master.dispose();
    _lottieCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final centerX = size.width / 2;
    final centerY = size.height * 0.42;

    return Scaffold(
      backgroundColor: _bg,
      body: Stack(
        alignment: Alignment.center,
        children: [
          // Radial glow
          Center(
            child: Container(
              width: size.width * 0.88,
              height: size.width * 0.88,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    const Color(0xFF80DEEA).withOpacity(0.13),
                    _bg.withOpacity(0.0),
                  ],
                ),
              ),
            ),
          ),

          // ── Single AnimatedBuilder for all canvas layers ──────────────────
          AnimatedBuilder(
            animation: _master,
            builder: (context, _) {
              final mx = _master.value;

              return SizedBox.expand(
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // ── MORPH CANVAS (caterpillar → cocoon) ───────────────────
                    // Visible from 0.0 → 0.68 (when lottie takes over)
                    if (mx < 0.68)
                      Positioned(
                        top: centerY - 45,
                        left: centerX + size.width * _catX.value - 70,
                        child: _MorphCanvas(
                          morphT: _morphT.value,
                          wiggle: _catWiggle.value,
                          catAlpha: _catAlpha.value,
                        ),
                      ),

                    // ── BURST ─────────────────────────────────────────────────
                    if (mx >= 0.62 && mx <= 0.71)
                      Positioned(
                        top: centerY - 45,
                        left: centerX - 45,
                        child: Opacity(
                          opacity: _burstAlpha.value.clamp(0.0, 1.0),
                          child: Transform.scale(
                            scale: _burstScale.value,
                            child: const _Burst(),
                          ),
                        ),
                      ),

                    // ── LOTTIE BUTTERFLY ──────────────────────────────────────
                    if (mx >= 0.62)
                      Positioned(
                        top: centerY - size.width * 0.36,
                        child: Opacity(
                          opacity: _lottieAlpha.value.clamp(0.0, 1.0),
                          child: Lottie.asset(
                            'assets/animations/gvm_butterfly.json',
                            controller: _lottieCtrl,
                            width: size.width * 0.75,
                            height: size.width * 0.75,
                            fit: BoxFit.contain,
                            onLoaded: (comp) {
                              _lottieCtrl.duration = comp.duration;
                              _lottieReady = true;
                              if (_master.value >= 0.63 && !_lottieStarted) {
                                _lottieStarted = true;
                                _lottieCtrl.forward();
                              }
                            },
                          ),
                        ),
                      ),

                    // ── LOGO ──────────────────────────────────────────────────
                    if (mx >= 0.87)
                      Center(
                        child: Opacity(
                          opacity: _logoAlpha.value.clamp(0.0, 1.0),
                          child: Transform.scale(
                            scale: _logoScale.value,
                            child: const _GvmLogo(),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// MORPH CANVAS — draws caterpillar fading into cocoon simultaneously
// morphT: 0=caterpillar, 1=cocoon
// catAlpha: opacity of caterpillar features (legs, eyes, antennae)
// ─────────────────────────────────────────────────────────────────────────────
class _MorphCanvas extends StatelessWidget {
  final double morphT;
  final double wiggle;
  final double catAlpha;

  const _MorphCanvas({
    required this.morphT,
    required this.wiggle,
    required this.catAlpha,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 140,
      height: 100,
      child: CustomPaint(
        painter: _MorphPainter(
          morphT: morphT,
          wiggle: wiggle,
          catAlpha: catAlpha,
        ),
      ),
    );
  }
}

class _MorphPainter extends CustomPainter {
  final double morphT;
  final double wiggle;
  final double catAlpha;

  _MorphPainter({
    required this.morphT,
    required this.wiggle,
    required this.catAlpha,
  });

  // Center of the canvas — everything converges here
  static const _cx = 70.0;
  static const _cy = 52.0;

  @override
  void paint(Canvas canvas, Size size) {
    _paintLegs(canvas);
    _paintSegments(canvas);
    _paintCocoon(canvas);
    _paintHead(canvas);
    _paintAntennae(canvas);
    _paintSilk(canvas);
    _paintStick(canvas);
  }

  // ── Legs ─────────────────────────────────────────────────────────────────
  void _paintLegs(Canvas canvas) {
    if (catAlpha <= 0.01) return;
    final bounce = math.sin(wiggle * math.pi * 7) * 3.0 * (1 - morphT);
    const segR = 11.5;
    const spacing = 21.0;
    final startX = _cx - 2 * spacing;

    final legPaint = Paint()
      ..color = Color.fromRGBO(46, 125, 50, catAlpha * (1 - morphT * 0.9))
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    for (int i = 1; i < 5; i++) {
      final rawX = startX + i * spacing;
      final cx = rawX + (_cx - rawX) * morphT * 0.8;
      final cy = _cy + bounce * (i % 2 == 0 ? 0.5 : -0.5);
      final sw = math.sin(wiggle * math.pi * 7 + i * 1.2) * 5 * (1 - morphT);
      final legLen = (segR + 7) * (1 - morphT * 0.85);
      canvas.drawLine(
        Offset(cx - 5, cy + segR - 2),
        Offset(cx - 11, cy + segR - 2 + legLen + sw),
        legPaint,
      );
      canvas.drawLine(
        Offset(cx + 5, cy + segR - 2),
        Offset(cx + 11, cy + segR - 2 + legLen - sw),
        legPaint,
      );
    }
  }

  // ── Body segments → merge into cocoon shape ───────────────────────────────
  void _paintSegments(Canvas canvas) {
    const segColors = [
      Color(0xFF4CAF50),
      Color(0xFF66BB6A),
      Color(0xFF81C784),
      Color(0xFF66BB6A),
      Color(0xFF4CAF50),
    ];
    const spacing = 21.0;
    final startX = _cx - 2 * spacing;
    final bounce = math.sin(wiggle * math.pi * 7) * 3.0 * (1 - morphT);
    const segR = 11.5;

    final outline = Paint()
      ..color = Color.fromRGBO(46, 125, 50, catAlpha * (1 - morphT * 0.7))
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    for (int i = 4; i >= 0; i--) {
      final rawX = startX + i * spacing;
      // Segments slide toward center as morphT increases
      final cx = rawX + (_cx - rawX) * morphT * 0.85;
      final cy = _cy + bounce * (i % 2 == 0 ? 0.6 : -0.6);

      // Radius: segments grow taller and narrower like cocoon forming
      final r = segR * (1.0 - morphT * 0.15);

      // Color cross-fades from green → gold
      final segColor = Color.lerp(
        segColors[i],
        const Color(0xFFDAA520),
        morphT,
      )!.withOpacity(catAlpha);

      canvas.drawCircle(Offset(cx, cy), r, Paint()..color = segColor);
      canvas.drawCircle(Offset(cx, cy), r, outline);

      // Shine dot
      canvas.drawCircle(
        Offset(cx - 3, cy - 3),
        r * 0.28,
        Paint()..color = Color.fromRGBO(255, 255, 255, catAlpha * 0.22),
      );
    }
  }

  // ── Cocoon oval grows in ──────────────────────────────────────────────────
  void _paintCocoon(Canvas canvas) {
    if (morphT <= 0.0) return;

    final w = 52.0 * morphT;
    final h = 72.0 * morphT;
    final alpha = morphT.clamp(0.0, 1.0);

    final cocoonPath = Path()
      ..moveTo(_cx, _cy - h * 0.46)
      ..cubicTo(
        _cx + w * 0.52,
        _cy - h * 0.30,
        _cx + w * 0.52,
        _cy + h * 0.22,
        _cx,
        _cy + h * 0.46,
      )
      ..cubicTo(
        _cx - w * 0.52,
        _cy + h * 0.22,
        _cx - w * 0.52,
        _cy - h * 0.30,
        _cx,
        _cy - h * 0.46,
      )
      ..close();

    canvas.drawPath(
      cocoonPath,
      Paint()
        ..shader =
            LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.fromRGBO(255, 213, 79, alpha),
                Color.fromRGBO(218, 165, 32, alpha),
                Color.fromRGBO(139, 105, 20, alpha),
              ],
            ).createShader(
              Rect.fromCenter(
                center: Offset(_cx, _cy),
                width: w * 2,
                height: h * 2,
              ),
            ),
    );
  }

  // ── Silk threads appear on cocoon ─────────────────────────────────────────
  void _paintSilk(Canvas canvas) {
    if (morphT < 0.35) return;
    final alpha = ((morphT - 0.35) / 0.65).clamp(0.0, 1.0);
    final h = 72.0 * morphT;
    final w = 52.0 * morphT;

    final silk = Paint()
      ..color = Color.fromRGBO(255, 255, 255, alpha * 0.28)
      ..strokeWidth = 0.9
      ..style = PaintingStyle.stroke;

    for (int i = 0; i < 5; i++) {
      final t = 0.20 + i * 0.14;
      final y = _cy - h * 0.40 + h * 0.80 * t;
      final sw = w * 0.45 * math.sin(t * math.pi);
      canvas.drawLine(Offset(_cx - sw, y), Offset(_cx + sw, y), silk);
    }
  }

  // ── Hanging stick ─────────────────────────────────────────────────────────
  void _paintStick(Canvas canvas) {
    if (morphT < 0.4) return;
    final alpha = ((morphT - 0.4) / 0.6).clamp(0.0, 1.0);
    final h = 72.0 * morphT;
    canvas.drawLine(
      Offset(_cx, _cy - h * 0.46),
      Offset(_cx, _cy - h * 0.46 - 14 * alpha),
      Paint()
        ..color = Color.fromRGBO(93, 64, 55, alpha)
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round,
    );
  }

  // ── Head morphs into cocoon top ───────────────────────────────────────────
  void _paintHead(Canvas canvas) {
    if (catAlpha <= 0.01) return;
    const spacing = 21.0;
    final startX = _cx - 2 * spacing;
    final rawHX = startX + 4 * spacing + 11.5 + 3;
    final hx = rawHX + (_cx - rawHX) * morphT * 0.85;
    final hy = _cy;
    final headR = 14.0 * (1.0 - morphT * 0.6);
    if (headR < 1) return;

    final headColor = Color.lerp(
      const Color(0xFF388E3C),
      const Color(0xFFDAA520),
      morphT,
    )!.withOpacity(catAlpha);

    canvas.drawCircle(Offset(hx, hy), headR, Paint()..color = headColor);
    canvas.drawCircle(
      Offset(hx, hy),
      headR,
      Paint()
        ..color = Color.fromRGBO(46, 125, 50, catAlpha * (1 - morphT * 0.7))
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke,
    );

    // Eyes fade out
    final eyeAlpha = catAlpha * (1 - morphT).clamp(0.0, 1.0);
    if (eyeAlpha > 0.05) {
      canvas.drawCircle(
        Offset(hx + 4, hy - 5),
        3.8 * (1 - morphT * 0.8),
        Paint()..color = Color.fromRGBO(255, 255, 255, eyeAlpha),
      );
      canvas.drawCircle(
        Offset(hx + 4, hy - 5),
        2.0 * (1 - morphT * 0.8),
        Paint()..color = Color.fromRGBO(0, 0, 0, eyeAlpha),
      );
    }
  }

  // ── Antennae shrink away ───────────────────────────────────────────────────
  void _paintAntennae(Canvas canvas) {
    if (catAlpha <= 0.01 || morphT > 0.7) return;
    final alpha = catAlpha * (1 - morphT / 0.7).clamp(0.0, 1.0);
    if (alpha <= 0.01) return;

    const spacing = 21.0;
    final startX = _cx - 2 * spacing;
    final rawHX = startX + 4 * spacing + 11.5 + 3;
    final hx = rawHX + (_cx - rawHX) * morphT * 0.85;
    final hy = _cy;
    final headR = 14.0 * (1.0 - morphT * 0.6);
    final len = 13.0 * (1 - morphT);

    final ap = Paint()
      ..color = Color.fromRGBO(46, 125, 50, alpha)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(hx - 3, hy - headR),
      Offset(hx - 10, hy - headR - len),
      ap,
    );
    canvas.drawLine(
      Offset(hx + 5, hy - headR),
      Offset(hx + 12, hy - headR - len),
      ap,
    );
    canvas.drawCircle(
      Offset(hx - 10, hy - headR - len),
      2.5 * (1 - morphT),
      Paint()..color = Color.fromRGBO(27, 94, 32, alpha),
    );
    canvas.drawCircle(
      Offset(hx + 12, hy - headR - len),
      2.5 * (1 - morphT),
      Paint()..color = Color.fromRGBO(27, 94, 32, alpha),
    );
  }

  @override
  bool shouldRepaint(_MorphPainter old) =>
      old.morphT != morphT || old.wiggle != wiggle || old.catAlpha != catAlpha;
}

// ─────────────────────────────────────────────────────────────────────────────
// BURST
// ─────────────────────────────────────────────────────────────────────────────
class _Burst extends StatelessWidget {
  const _Burst();

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 90,
    height: 90,
    child: CustomPaint(painter: _BurstPainter()),
  );
}

class _BurstPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final paint = Paint()..style = PaintingStyle.fill;
    for (int i = 0; i < 16; i++) {
      final angle = (i / 16) * 2 * math.pi;
      paint.color =
          (i % 2 == 0 ? const Color(0xFF00BCD4) : const Color(0xFF7B1FA2))
              .withOpacity(0.92);
      canvas.drawPath(
        Path()
          ..moveTo(
            cx + size.width * 0.12 * math.cos(angle - 0.12),
            cy + size.width * 0.12 * math.sin(angle - 0.12),
          )
          ..lineTo(
            cx + size.width * 0.48 * math.cos(angle),
            cy + size.width * 0.48 * math.sin(angle),
          )
          ..lineTo(
            cx + size.width * 0.12 * math.cos(angle + 0.12),
            cy + size.width * 0.12 * math.sin(angle + 0.12),
          )
          ..close(),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_) => false;
}

// ─────────────────────────────────────────────────────────────────────────────
// GVM LOGO — transparent PNG only, no "Touch" text
// ─────────────────────────────────────────────────────────────────────────────
class _GvmLogo extends StatelessWidget {
  const _GvmLogo();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset(
          'assets/images/logo.png',
          width: 180,
          height: 180,
          fit: BoxFit.contain,
        ),
        const SizedBox(height: 8),
        Text(
          'Your Church, Always With You',
          style: TextStyle(
            fontSize: 13,
            color: const Color(0xFF46348F).withOpacity(0.60),
            letterSpacing: 1.2,
          ),
        ),
      ],
    );
  }
}
