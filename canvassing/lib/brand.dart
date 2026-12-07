import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Lookout Canvass brand: colors, type, logo and the app theme.
class Brand {
  Brand._();

  static const navy = Color(0xFF18213F);
  static const orange = Color(0xFFF07C2E);
  static const cream = Color(0xFFF4F3EF);
  static const slate = Color(0xFF545B73);
  static const mist = Color(0xFFAEB6CF);

  /// Hairline borders on cream and white.
  static const line = Color(0xFFE2DFD6);

  /// Headings and the wordmark.
  static const display = 'SpaceGrotesk';

  /// Everything else.
  static const body = 'Inter';

  static const name = 'Lookout Canvass';
}

/// The OO binoculars mark. Two lenses joined by a bridge, each with an
/// orange pupil looking up and to the right.
class LookoutMark extends StatelessWidget {
  /// Height of the mark. Width is about 1.9 times this.
  final double height;

  /// Cream lenses for dark backgrounds (the app icon look).
  final bool onDark;

  const LookoutMark({super.key, this.height = 32, this.onDark = false});

  static const double aspect = 200 / 105;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: Brand.name,
      child: CustomPaint(
        size: Size(height * aspect, height),
        painter: _MarkPainter(onDark: onDark),
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  final bool onDark;
  const _MarkPainter({required this.onDark});

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn on a 200 x 105 grid, scaled to fit.
    final s = size.height / 105;
    canvas.scale(s);
    final frame = Paint()..color = onDark ? Brand.cream : Brand.navy;
    final lens = Paint()..color = onDark ? Brand.navy : Colors.white;
    final pupil = Paint()..color = Brand.orange;
    const r = 52.5, cy = 52.5;
    const left = Offset(r, cy), right = Offset(200 - r, cy);

    canvas.drawCircle(left, r, frame);
    canvas.drawCircle(right, r, frame);
    canvas.drawRect(Rect.fromLTRB(left.dx, cy - 42, right.dx, cy - 17), frame);
    canvas.drawCircle(left, 36, lens);
    canvas.drawCircle(right, 36, lens);
    canvas.drawCircle(left + const Offset(11, -10), 13, pupil);
    canvas.drawCircle(right + const Offset(11, -10), 13, pupil);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.onDark != onDark;
}

/// "L[OO]kout Canvass" on one line.
class LookoutWordmark extends StatelessWidget {
  final double fontSize;
  final bool onDark;

  /// Leave off "Canvass" where space is tight.
  final bool showCanvass;

  const LookoutWordmark({
    super.key,
    this.fontSize = 28,
    this.onDark = false,
    this.showCanvass = true,
  });

  @override
  Widget build(BuildContext context) {
    final ink = onDark ? Brand.cream : Brand.navy;
    final soft = onDark ? Brand.mist : Brand.slate;
    final markHeight = fontSize * 0.74;
    return Semantics(
      label: showCanvass ? Brand.name : 'Lookout',
      excludeSemantics: true,
      child: Text.rich(
        TextSpan(
          style: TextStyle(
            fontFamily: Brand.display,
            fontSize: fontSize,
            height: 1,
            letterSpacing: -0.02 * fontSize,
          ),
          children: [
            TextSpan(
              text: 'L',
              style: TextStyle(color: ink, fontWeight: FontWeight.w700),
            ),
            WidgetSpan(
              alignment: PlaceholderAlignment.baseline,
              baseline: TextBaseline.alphabetic,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: fontSize * 0.03),
                child: _BaselineBox(
                  // Sit a hair below the baseline, like a round letter.
                  baseline: markHeight * 0.97,
                  child: LookoutMark(height: markHeight, onDark: onDark),
                ),
              ),
            ),
            TextSpan(
              text: 'kout',
              style: TextStyle(color: ink, fontWeight: FontWeight.w700),
            ),
            if (showCanvass)
              TextSpan(
                text: ' Canvass',
                style: TextStyle(color: soft, fontWeight: FontWeight.w400),
              ),
          ],
        ),
      ),
    );
  }
}

/// Mark over "Lookout" over spaced-out "CANVASS".
class LookoutStacked extends StatelessWidget {
  final double size;
  const LookoutStacked({super.key, this.size = 1});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: Brand.name,
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LookoutMark(height: 52 * size),
          SizedBox(height: 14 * size),
          Text(
            'Lookout',
            style: TextStyle(
              fontFamily: Brand.display,
              fontWeight: FontWeight.w700,
              fontSize: 34 * size,
              height: 1,
              letterSpacing: -0.6 * size,
              color: Brand.navy,
            ),
          ),
          SizedBox(height: 8 * size),
          Text(
            'CANVASS',
            style: TextStyle(
              fontFamily: Brand.display,
              fontWeight: FontWeight.w500,
              fontSize: 13 * size,
              letterSpacing: 6 * size,
              color: Brand.slate,
            ),
          ),
        ],
      ),
    );
  }
}

/// Gives a non-text widget a baseline so it can line up with letters.
class _BaselineBox extends SingleChildRenderObjectWidget {
  final double baseline;
  const _BaselineBox({required this.baseline, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBaselineBox(baseline);

  @override
  void updateRenderObject(BuildContext context, _RenderBaselineBox r) {
    r.baseline = baseline;
  }
}

class _RenderBaselineBox extends RenderProxyBox {
  _RenderBaselineBox(this._baseline);
  double _baseline;
  set baseline(double v) {
    if (v == _baseline) return;
    _baseline = v;
    markNeedsLayout();
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) => _baseline;
}

/// The app theme: warm cream paper, navy ink, orange used sparingly.
ThemeData lookoutTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: Brand.navy,
        dynamicSchemeVariant: DynamicSchemeVariant.neutral,
      ).copyWith(
        primary: Brand.navy,
        onPrimary: Colors.white,
        primaryContainer: const Color(0xFFE3E6F0),
        onPrimaryContainer: Brand.navy,
        secondary: Brand.orange,
        onSecondary: Colors.white,
        secondaryContainer: const Color(0xFFFDE8D8),
        onSecondaryContainer: const Color(0xFF6B3410),
        tertiary: Brand.slate,
        surface: Colors.white,
        onSurface: Brand.navy,
        onSurfaceVariant: Brand.slate,
        surfaceContainerLowest: Colors.white,
        surfaceContainerLow: const Color(0xFFFAF9F6),
        surfaceContainer: Brand.cream,
        surfaceContainerHigh: const Color(0xFFEDEBE5),
        surfaceContainerHighest: const Color(0xFFE6E3DB),
        outline: const Color(0xFFB9B6AC),
        outlineVariant: Brand.line,
        surfaceTint: Colors.transparent,
        error: const Color(0xFFB3261E),
      );

  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: Brand.body,
    visualDensity: VisualDensity.adaptivePlatformDensity,
  );
  final t = base.textTheme;
  TextStyle? display(TextStyle? s, FontWeight w, {double? spacing}) =>
      s?.copyWith(
        fontFamily: Brand.display,
        fontWeight: w,
        letterSpacing: spacing ?? -0.3,
        color: Brand.navy,
      );

  final radius = BorderRadius.circular(10);
  final hairline = BorderSide(color: scheme.outlineVariant);

  return base.copyWith(
    scaffoldBackgroundColor: Brand.cream,
    textTheme: t.copyWith(
      displaySmall: display(t.displaySmall, FontWeight.w700, spacing: -1),
      headlineLarge: display(t.headlineLarge, FontWeight.w700, spacing: -0.8),
      headlineMedium: display(t.headlineMedium, FontWeight.w700, spacing: -0.6),
      headlineSmall: display(t.headlineSmall, FontWeight.w700, spacing: -0.4),
      titleLarge: display(t.titleLarge, FontWeight.w600),
      // Material's default letter spacing reads loose with Inter.
      titleMedium: t.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      titleSmall: t.titleSmall?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      bodyLarge: t.bodyLarge?.copyWith(letterSpacing: 0),
      bodyMedium: t.bodyMedium?.copyWith(letterSpacing: 0),
      bodySmall: t.bodySmall?.copyWith(letterSpacing: 0),
      labelLarge: t.labelLarge?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      labelMedium: t.labelMedium?.copyWith(letterSpacing: 0.1),
      labelSmall: t.labelSmall?.copyWith(letterSpacing: 0.2),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Brand.cream,
      foregroundColor: Brand.navy,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: const TextStyle(
        fontFamily: Brand.display,
        fontWeight: FontWeight.w700,
        fontSize: 22,
        letterSpacing: -0.4,
        color: Brand.navy,
      ),
      shape: Border(bottom: hairline),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      margin: const EdgeInsets.symmetric(vertical: 5),
      shape: RoundedRectangleBorder(borderRadius: radius, side: hairline),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: scheme.outline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: scheme.outline.withAlpha(150)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: Brand.navy, width: 1.6),
      ),
      floatingLabelStyle: const TextStyle(color: Brand.navy),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: const TextStyle(
          fontFamily: Brand.body,
          fontWeight: FontWeight.w600,
          fontSize: 15,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Brand.navy,
        side: BorderSide(color: scheme.outline),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: Brand.navy,
        textStyle: const TextStyle(
          fontFamily: Brand.body,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: Brand.navy,
        selectedForegroundColor: Colors.white,
        foregroundColor: Brand.navy,
        backgroundColor: Colors.white,
        side: BorderSide(color: scheme.outline.withAlpha(150)),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: Brand.navy,
      secondarySelectedColor: Brand.navy,
      checkmarkColor: Colors.white,
      side: BorderSide(color: scheme.outlineVariant),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      labelStyle: const TextStyle(
        fontFamily: Brand.body,
        fontSize: 13,
        color: Brand.navy,
      ),
      secondaryLabelStyle: const TextStyle(
        fontFamily: Brand.body,
        fontSize: 13,
        color: Colors.white,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 68,
      indicatorColor: Brand.cream,
      indicatorShape: RoundedRectangleBorder(borderRadius: radius),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontFamily: Brand.body,
          fontSize: 12,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w500,
          color: states.contains(WidgetState.selected)
              ? Brand.navy
              : Brand.slate,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? Brand.navy
              : Brand.slate,
        ),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: Brand.orange,
      foregroundColor: Colors.white,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      extendedTextStyle: const TextStyle(
        fontFamily: Brand.body,
        fontWeight: FontWeight.w600,
        fontSize: 15,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Brand.navy,
      contentTextStyle: const TextStyle(
        fontFamily: Brand.body,
        color: Colors.white,
      ),
      actionTextColor: Brand.orange,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titleTextStyle: const TextStyle(
        fontFamily: Brand.display,
        fontWeight: FontWeight.w700,
        fontSize: 22,
        letterSpacing: -0.3,
        color: Brand.navy,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: radius, side: hairline),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: Brand.navy),
    listTileTheme: const ListTileThemeData(iconColor: Brand.slate),
  );
}
