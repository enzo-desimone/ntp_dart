import 'package:material_ui/material_ui.dart';

const _sky = Color(0xFF62AEFF);
const _ink = Color(0xFF071D49);
const _night = Color(0xFF04122F);
const _paper = Color(0xFFFFFDF8);
const _yellow = Color(0xFFFFD21F);
const _coral = Color(0xFFFF5A3C);

/// A running track: sky blue by day, floodlit by night.
///
/// - `tertiaryContainer`: the faces of the clocks.
/// - `secondaryContainer`: the winner.
/// - `errorContainer`: a phone with the wrong time.
/// - `inverseSurface`: the panel with the results.
ThemeData raceTheme(Brightness brightness) {
  final colors = switch (brightness) {
    Brightness.light => const ColorScheme.light(
      surface: _sky,
      onSurface: _ink,
      onSurfaceVariant: _ink,
      primary: _ink,
      onPrimary: _paper,
      outlineVariant: _paper,
      tertiaryContainer: _paper,
      onTertiaryContainer: _ink,
      secondaryContainer: _yellow,
      onSecondaryContainer: _ink,
      errorContainer: _coral,
      onErrorContainer: _ink,
      inverseSurface: _ink,
      onInverseSurface: _paper,
      inversePrimary: _yellow,
    ),
    Brightness.dark => const ColorScheme.dark(
      surface: _night,
      onSurface: Color(0xFFA9D2FF),
      onSurfaceVariant: Color(0xFFA9D2FF),
      primary: _sky,
      onPrimary: _night,
      outlineVariant: Color(0xFF2A5595),
      tertiaryContainer: Color(0xFFE6F1FF),
      onTertiaryContainer: _ink,
      secondaryContainer: _yellow,
      onSecondaryContainer: _ink,
      errorContainer: _coral,
      onErrorContainer: _ink,
      inverseSurface: Color(0xFF0B2759),
      onInverseSurface: Color(0xFFDCEBFF),
      inversePrimary: _yellow,
    ),
  };
  final base = ThemeData(
    colorScheme: colors,
    fontFamily: 'Libre Franklin',
    splashFactory: NoSplash.splashFactory,
  );
  final text = base.textTheme.apply(
    bodyColor: colors.onSurface,
    displayColor: colors.onSurface,
  );
  TextStyle? strong(TextStyle? style, double size) => style?.copyWith(
    fontFeatures: noLigatures,
    fontWeight: FontWeight.w800,
    fontSize: size,
    letterSpacing: -0.2,
  );
  TextStyle? body(TextStyle? style, double size) => style?.copyWith(
    fontFeatures: noLigatures,
    fontWeight: FontWeight.w500,
    fontSize: size,
    height: 1.4,
    letterSpacing: 0,
  );
  const shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(8)),
  );
  WidgetStateProperty<BorderSide?> focusOutline(Color color) =>
      WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.focused)
            ? BorderSide(color: color, width: 3)
            : null,
      );

  return base.copyWith(
    textTheme: text.copyWith(
      displayLarge: text.displayLarge?.copyWith(
        fontFeatures: noLigatures,
        fontWeight: FontWeight.w800,
        height: 1.04,
      ),
      titleLarge: strong(text.titleLarge, 20),
      titleMedium: strong(text.titleMedium, 16),
      bodyLarge: body(text.bodyLarge, 17),
      bodyMedium: body(text.bodyMedium, 15),
      labelLarge: strong(text.labelLarge, 15),
    ),
    textSelectionTheme: TextSelectionThemeData(
      selectionColor: _sky.withValues(alpha: 0.45),
      selectionHandleColor: _sky,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: shape,
        minimumSize: const Size(48, 48),
        disabledBackgroundColor: colors.primary.withValues(alpha: 0.16),
        disabledForegroundColor: colors.onSurface,
      ).copyWith(side: focusOutline(_yellow)),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: shape,
        foregroundColor: colors.onSurface,
        minimumSize: const Size(48, 48),
      ).copyWith(side: focusOutline(_yellow)),
    ),
  );
}

/// The typeface of times and code.
const monospace = 'JetBrains Mono';

/// Keeps the characters apart: "fi" loses its dot, and "://" its spacing.
const noLigatures = [FontFeature.disable('liga'), FontFeature.disable('calt')];
