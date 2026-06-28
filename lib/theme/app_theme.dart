import 'dart:math' as math;
import 'package:flutter/material.dart';

// =============================================================================
//  🦇 APP COLOUR PALETTE — Batman Theme
// =============================================================================
class AppColors {
  AppColors._();

  // ── Brand ─────────────────────────────────────────────────────────────────
  /// Primary accent — batman yellow (tab indicators, buttons, switches)
  static const Color primary = Color(0xFFFFD700);

  /// Secondary — dark gold (text buttons, success states)
  static const Color secondary = Color(0xFFB8960C);

  /// Accent — amber/orange (warnings, highlights)
  static const Color accent = Color(0xFFFFA500);

  // ── Backgrounds ───────────────────────────────────────────────────────────
  /// Main scaffold background (deep dark)
  static const Color background = Color(0xFF0A0A0A);

  /// Card / surface background
  static const Color surface = Color(0xFF1A1A1A);

  /// Dark recorder / media background
  static const Color darkSurface = Color(0xFF050505);

  // ── Text ──────────────────────────────────────────────────────────────────
  /// Primary text — off-white / light silver
  static const Color text = Color(0xFFE8E8E8);

  /// Secondary / muted text
  static const Color mutedText = Color(0xFF8A8A8A);

  /// Gold used on cards, labels, headings
  static const Color brown = Color(0xFFB8860B);

  /// Light text on dark backgrounds
  static const Color lightText = Color(0xFFF4F4F5);

  /// Text/icons placed on filled dark or image areas.
  static const Color inverseText = Color(0xFFFFFFFF);

  /// Dark text/icons placed on yellow or light accent areas.
  static const Color onAccent = background;

  /// Extra-muted utility text/icons.
  static const Color quietText = Color(0xFF52525B);

  /// Disabled/destructive menu text/icons.
  static const Color destructive = Color(0xFFD32F2F);

  // ── Semantic ──────────────────────────────────────────────────────────────
  static const Color success = Color(0xFF2E7D32);
  static const Color warning = Color(0xFFFFD700);
  static const Color danger = Color(0xFFB71C1C);
  static const Color info = Color(0xFF1565C0);

  // ── Utility overlays / borders / shadows ─────────────────────────────────
  static const Color transparent = Color(0x00000000);
  static const Color divider = Color(0x1AFFFFFF);
  static const Color dividerSubtle = Color(0x14FFFFFF);
  static const Color imageScrim = Color(0x73000000);
  static const Color shadowLight = Color(0x33000000);
  static const Color shadowMedium = Color(0x40000000);
  static const Color shadowStrong = Color(0x66000000);
  static const Color shadowExtraStrong = Color(0x73000000);
  static const Color commentOverlay = Color(0x8A000000);
  static const Color menuOverlay = Color(0xDD000000);

  // ── Recorder UI (dark island) ─────────────────────────────────────────────
  static const Color recorderBg = Color(0xFF050505);
  static const Color recorderBorder = Color(0xFF2A2A2A);
  static const Color recorderRed = Color(0xFFEF4444);
  static const Color recorderOrange = Color(0xFFFFD700);
  static const Color recorderGreen = Color(0xFF22C55E);
  static const Color recorderWavePlayed = Color(0xFFFFD700);
  static const Color recorderWaveIdle = Color(0xFF2A2A2A);

  // ── Batman header — sky / scene ────────────────────────────────────────────
  static const Color sunSky = Color(0xFF0A0A0A); // dark night sky
  static const Color sunAmber = Color(0xFF1A1A1A); // dark mid
  static const Color sunGrass = Color(0xFF111111); // dark bottom
  static const Color sunDisc = Color(0xFFFFD700); // bat-signal yellow
  static const Color sunGlow = Color(0xFFFFC200); // signal glow
  static const Color grassLight = Color(0xFF1C1C1C); // dark strip
  static const Color grassDark = Color(0xFF0F0F0F); // darker layer
  static const Color pollen = Color(0xFFFFD700); // floating gold dots

  // ── Batman header — logo parts ─────────────────────────────────────────────
  static const Color flowerStem = Color(0xFF2A2A2A); // dark structures
  static const Color flowerLeaf = Color(0xFF1F1F1F); // darker elements
  static const Color petalOuter = Color(0xFFFFD700); // batman yellow
  static const Color petalOuterDark = Color(0xFFB8960C); // dark gold
  static const Color petalInner = Color(0xFFFFC200); // inner gold
  static const Color seedCenter = Color(0xFF0A0A0A); // dark center
  static const Color seedCenterInner = Color(0xFF050505); // deepest dark
  static const Color seedDot = Color(0xFF2A2A2A); // dark dot ring
  static const Color petalEdge = Color(0xFF8A6A00);
  static const Color wallpaperLeaf = Color(0xFF111111);

  // ── Batman header — text overlay ───────────────────────────────────────────
  static const Color headerTitleText = Color(0xFFFFD700); // gold title
  static const Color headerSubtitleText = Color(
    0xFFB8960C,
  ); // dark gold subtitle
  static const Color headerGlowTop = Color(0xFFFFD700); // gold glow
  static const Color headerShadowBottom = Color(
    0xFF000000,
  ); // pure black shadow

  // ── Mood card gradients ────────────────────────────────────────────────────
  static const List<Color> moodAnger = [Color(0xFF7F0000), Color(0xFF4A0000)];
  static const List<Color> moodJealousy = [
    Color(0xFF1A1A1A),
    Color(0xFF0F0F0F),
  ];
  static const List<Color> moodEnvy = [Color(0xFF1B2A1B), Color(0xFF0F1A0F)];
  static const List<Color> moodAnxiety = [Color(0xFF0A0A2A), Color(0xFF050515)];
  static const List<Color> moodSadness = [Color(0xFF0A0A1E), Color(0xFF050510)];
  static const List<Color> moodHappy = [Color(0xFF3A2A00), Color(0xFF2A1A00)];
  static const List<Color> moodFear = [Color(0xFF1A001A), Color(0xFF100010)];
  static const List<Color> moodLoneliness = [
    Color(0xFF001A0A),
    Color(0xFF001505),
  ];
  static const List<Color> moodToughTimes = [
    Color(0xFF111111),
    Color(0xFF1A1A1A),
  ];
  static const List<Color> moodLust = [Color(0xFF2A000F), Color(0xFF1A0008)];
  static const List<Color> moodWorries = [Color(0xFF1A1000), Color(0xFF100A00)];
  static const List<Color> moodAddictions = [
    Color(0xFF0A0A0A),
    Color(0xFF151515),
  ];
}

// =============================================================================
//  📐 SPACING & RADIUS — change once, applies everywhere
// =============================================================================
class AppSpacing {
  AppSpacing._();
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;
}

class AppRadius {
  AppRadius._();
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 26;
  static const double pill = 100;
}

// =============================================================================
//  🔤 TEXT STYLES
// =============================================================================
class AppTextStyles {
  AppTextStyles._();

  static const TextStyle displayLarge = TextStyle(
    color: AppColors.text,
    fontSize: 28,
    fontWeight: FontWeight.w800,
    fontFamily: 'Roboto',
  );

  static const TextStyle titleLarge = TextStyle(
    color: AppColors.text,
    fontSize: 22,
    fontWeight: FontWeight.w800,
  );

  static const TextStyle titleMedium = TextStyle(
    color: AppColors.text,
    fontSize: 18,
    fontWeight: FontWeight.w700,
  );

  static const TextStyle cardLabel = TextStyle(
    color: AppColors.brown,
    fontSize: 14,
    fontWeight: FontWeight.bold,
  );

  static const TextStyle cardSubLabel = TextStyle(
    color: AppColors.brown,
    fontSize: 13,
    fontWeight: FontWeight.w600,
  );

  static const TextStyle bodyLarge = TextStyle(
    color: AppColors.text,
    fontSize: 16,
  );

  static const TextStyle bodyMedium = TextStyle(
    color: AppColors.text,
    fontSize: 14,
  );

  static const TextStyle bodySmall = TextStyle(
    color: AppColors.mutedText,
    fontSize: 12,
  );

  static const TextStyle chipLabel = TextStyle(
    color: AppColors.brown,
    fontSize: 11,
    fontWeight: FontWeight.w600,
  );

  static const TextStyle recorderTimer = TextStyle(
    fontFamily: 'monospace',
    fontSize: 44,
    letterSpacing: 2,
    color: AppColors.lightText,
  );

  static const TextStyle recorderStatus = TextStyle(
    fontSize: 11,
    letterSpacing: 2,
    color: AppColors.quietText,
  );
}

// =============================================================================
//  🦇 AppTheme — Batman dark theme
// =============================================================================
class AppTheme {
  static const Color primary = AppColors.primary;
  static const Color secondary = AppColors.secondary;
  static const Color accent = AppColors.accent;
  static const Color background = AppColors.background;
  static const Color surface = AppColors.surface;
  static const Color text = AppColors.text;
  static const Color mutedText = AppColors.mutedText;
  static const Color success = AppColors.success;
  static const Color warning = AppColors.warning;
  static const Color danger = AppColors.danger;

  static ThemeData get light {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      brightness: Brightness.dark,
      primary: AppColors.primary,
      secondary: AppColors.secondary,
      surface: AppColors.surface,
      error: AppColors.danger,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: Colors.transparent,
      fontFamily: 'Roboto',
      splashFactory: NoSplash.splashFactory,
      splashColor: AppColors.transparent,
      highlightColor: AppColors.transparent,
      hoverColor: AppColors.primary.withValues(alpha: 0.06),
      focusColor: AppColors.primary.withValues(alpha: 0.10),

      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.text,
        surfaceTintColor: AppColors.transparent,
        titleTextStyle: AppTextStyles.titleLarge.copyWith(fontSize: 20),
      ),

      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: AppColors.surface,
        selectedItemColor: AppColors.primary,
        unselectedItemColor: AppColors.mutedText,
        type: BottomNavigationBarType.fixed,
        selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),

      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          side: BorderSide(color: AppColors.primary.withOpacity(0.22)),
        ),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        labelStyle: const TextStyle(color: AppColors.mutedText),
        hintStyle: const TextStyle(color: AppColors.mutedText),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          borderSide: BorderSide(color: AppColors.primary.withOpacity(0.22)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.4),
        ),
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.onAccent,
          elevation: 0,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg + 2,
            vertical: AppSpacing.md + 2,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.primary,
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
          overlayColor: AppColors.primary.withValues(alpha: 0.10),
        ),
      ),

      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: AppColors.primary,
          highlightColor: AppColors.primary.withValues(alpha: 0.10),
          hoverColor: AppColors.primary.withValues(alpha: 0.06),
          focusColor: AppColors.primary.withValues(alpha: 0.10),
        ),
      ),

      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.primary
              : AppColors.mutedText,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.primary.withOpacity(0.28)
              : AppColors.mutedText.withOpacity(0.18),
        ),
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.surface,
        contentTextStyle: const TextStyle(color: AppColors.text),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          side: BorderSide(color: AppColors.primary.withOpacity(0.4)),
        ),
      ),

      textTheme: const TextTheme(
        titleLarge: AppTextStyles.titleLarge,
        titleMedium: AppTextStyles.titleMedium,
        bodyLarge: AppTextStyles.bodyLarge,
        bodyMedium: AppTextStyles.bodyMedium,
        bodySmall: AppTextStyles.bodySmall,
      ),

      dividerTheme: DividerThemeData(
        color: AppColors.dividerSubtle,
        thickness: 1,
      ),
    );
  }
}

class SunflowerWallpaperPainter extends CustomPainter {
  // Batman dark palette
  static const Color _bg = AppColors.background;
  static const Color _stem = AppColors.flowerStem;
  static const Color _leaf = AppColors.flowerLeaf;
  static const Color _petalA = AppColors.petalOuter;
  static const Color _petalB = AppColors.petalOuterDark;
  static const Color _petalEdge = AppColors.petalEdge;
  static const Color _centerOuter = AppColors.seedCenter;
  static const Color _centerInner = AppColors.wallpaperLeaf;
  static const Color _centerDot = AppColors.pollen;
  static const Color _heart = AppColors.pollen;
  static const Color _dot = AppColors.seedDot;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = _bg);

    final rng = math.Random(12345);

    const double colSpacing = 120.0;
    const double rowSpacing = 130.0;
    final int cols = (w / colSpacing).ceil() + 1;
    final int rows = (h / rowSpacing).ceil() + 1;

    final List<Offset> flowerPositions = [];

    for (int row = 0; row < rows; row++) {
      for (int col = 0; col < cols; col++) {
        final double xOff = (rng.nextDouble() - 0.5) * 36;
        final double yOff = (rng.nextDouble() - 0.5) * 36;
        final double colStagger = (col % 2 == 0) ? 0 : rowSpacing * 0.45;

        final pos = Offset(
          col * colSpacing + colSpacing * 0.5 + xOff,
          row * rowSpacing + colStagger + yOff,
        );

        if (pos.dx < -colSpacing || pos.dx > w + colSpacing) continue;
        if (pos.dy < -rowSpacing || pos.dy > h + rowSpacing) continue;

        flowerPositions.add(pos);
        final double r = 14 + rng.nextDouble() * 10;
        final double tilt = (rng.nextDouble() - 0.5) * 0.18;
        _drawSunflower(canvas, pos, r, tilt);
      }
    }

    final int sprigCount = (flowerPositions.length * 0.55).round();
    for (int i = 0; i < sprigCount; i++) {
      final pos = Offset(rng.nextDouble() * w, rng.nextDouble() * h);
      if (flowerPositions.any((p) => (p - pos).distance < 40)) continue;
      _drawLeafSprig(canvas, pos, rng.nextDouble() * math.pi * 2);
    }

    final int heartCount = (flowerPositions.length * 0.65).round();
    for (int i = 0; i < heartCount; i++) {
      final pos = Offset(rng.nextDouble() * w, rng.nextDouble() * h);
      if (flowerPositions.any((p) => (p - pos).distance < 35)) continue;
      _drawTinyHeart(canvas, pos, 4.0 + rng.nextDouble() * 3.0);
    }

    final dotPaint = Paint()..color = _dot;
    for (int i = 0; i < 90; i++) {
      canvas.drawCircle(
        Offset(rng.nextDouble() * w, rng.nextDouble() * h),
        0.8 + rng.nextDouble() * 1.3,
        dotPaint,
      );
    }
  }

  void _drawSunflower(Canvas canvas, Offset base, double r, double tilt) {
    canvas.save();
    canvas.translate(base.dx, base.dy);
    canvas.rotate(tilt);

    final stemLen = r * 3.2;
    canvas.drawLine(
      Offset(0, stemLen),
      Offset.zero,
      Paint()
        ..color = _stem
        ..strokeWidth = r * 0.14
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );

    _drawLeaf(canvas, Offset(0, stemLen * 0.55), r * 0.85, -0.55);
    _drawLeaf(canvas, Offset(0, stemLen * 0.30), r * 0.70, 0.55);

    const int petalCount = 16;
    final petalW = r * 0.28;
    final petalH = r * 0.68;
    final petalDist = r * 0.38;

    for (int i = 0; i < petalCount; i++) {
      final angle = (i * 2 * math.pi) / petalCount - math.pi / 2;
      canvas.save();
      canvas.rotate(angle);
      final rect = Rect.fromCenter(
        center: Offset(0, -(petalDist + petalH * 0.5)),
        width: petalW * 2,
        height: petalH * 2,
      );
      canvas.drawOval(rect, Paint()..color = i % 2 == 0 ? _petalA : _petalB);
      canvas.drawOval(
        rect,
        Paint()
          ..color = _petalEdge
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.6,
      );
      canvas.restore();
    }

    final centerR = r * 0.38;
    canvas.drawCircle(Offset.zero, centerR, Paint()..color = _centerOuter);
    canvas.drawCircle(
      Offset.zero,
      centerR * 0.80,
      Paint()..color = _centerInner,
    );

    final dotPaint = Paint()..color = _centerDot;
    const int gridN = 3;
    final step = centerR * 0.30;
    for (int row = -gridN; row <= gridN; row++) {
      for (int col = -gridN; col <= gridN; col++) {
        final dx = col * step;
        final dy = row * step;
        if (dx * dx + dy * dy < (centerR * 0.76) * (centerR * 0.76)) {
          canvas.drawCircle(Offset(dx, dy), centerR * 0.08, dotPaint);
        }
      }
    }

    canvas.restore();
  }

  void _drawLeaf(Canvas canvas, Offset tip, double size, double angle) {
    canvas.save();
    canvas.translate(tip.dx, tip.dy);
    canvas.rotate(angle);
    final path = Path()
      ..moveTo(0, 0)
      ..cubicTo(
        -size * 0.42,
        -size * 0.28,
        -size * 0.42,
        -size * 0.82,
        0,
        -size,
      )
      ..cubicTo(size * 0.42, -size * 0.82, size * 0.42, -size * 0.28, 0, 0);
    canvas.drawPath(path, Paint()..color = _leaf);
    canvas.drawLine(
      Offset.zero,
      Offset(0, -size),
      Paint()
        ..color = _stem
        ..strokeWidth = 0.7
        ..style = PaintingStyle.stroke,
    );
    canvas.restore();
  }

  void _drawLeafSprig(Canvas canvas, Offset pos, double rotation) {
    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    canvas.rotate(rotation);
    canvas.drawLine(
      Offset.zero,
      const Offset(0, -16),
      Paint()
        ..color = _stem
        ..strokeWidth = 1.1
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );
    _drawLeaf(canvas, const Offset(0, -7), 8, -0.65);
    _drawLeaf(canvas, const Offset(0, -12), 6, 0.60);
    canvas.restore();
  }

  void _drawTinyHeart(Canvas canvas, Offset center, double size) {
    final s = size;
    final path = Path();
    path.moveTo(center.dx, center.dy + s * 0.30);
    path.cubicTo(
      center.dx - s * 1.0,
      center.dy - s * 0.45,
      center.dx - s * 1.0,
      center.dy - s * 1.35,
      center.dx,
      center.dy - s * 0.55,
    );
    path.cubicTo(
      center.dx + s * 1.0,
      center.dy - s * 1.35,
      center.dx + s * 1.0,
      center.dy - s * 0.45,
      center.dx,
      center.dy + s * 0.30,
    );
    canvas.drawPath(path, Paint()..color = _heart);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
