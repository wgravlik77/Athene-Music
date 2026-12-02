import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _lightScheme = ColorScheme(
  brightness: Brightness.light,
  primary: Colors.black,
  onPrimary: Colors.white,
  primaryContainer: Color(0xFFE8E8E8),
  onPrimaryContainer: Colors.black,
  secondary: Color(0xFF4A4A4A),
  onSecondary: Colors.white,
  secondaryContainer: Color(0xFFE8E8E8),
  onSecondaryContainer: Colors.black,
  error: Color(0xFF383838),
  onError: Colors.white,
  errorContainer: Color(0xFFE8E8E8),
  onErrorContainer: Colors.black,
  surface: Colors.white,
  onSurface: Colors.black,
  surfaceContainerLowest: Colors.white,
  surfaceContainerLow: Color(0xFFF8F8F8),
  surfaceContainer: Color(0xFFF2F2F2),
  surfaceContainerHigh: Color(0xFFE9E9E9),
  surfaceContainerHighest: Color(0xFFE2E2E2),
  onSurfaceVariant: Color(0xFF555555),
  outline: Color(0xFF767676),
  outlineVariant: Color(0xFFD5D5D5),
  inverseSurface: Color(0xFF1C1C1C),
  onInverseSurface: Color(0xFFFAFAFA),
  inversePrimary: Colors.white,
);

const _darkScheme = ColorScheme(
  brightness: Brightness.dark,
  primary: Colors.white,
  onPrimary: Colors.black,
  primaryContainer: Color(0xFF303030),
  onPrimaryContainer: Colors.white,
  secondary: Color(0xFFC6C6C6),
  onSecondary: Colors.black,
  secondaryContainer: Color(0xFF303030),
  onSecondaryContainer: Colors.white,
  error: Color(0xFFE0E0E0),
  onError: Colors.black,
  errorContainer: Color(0xFF303030),
  onErrorContainer: Colors.white,
  surface: Colors.black,
  onSurface: Colors.white,
  surfaceContainerLowest: Colors.black,
  surfaceContainerLow: Color(0xFF101010),
  surfaceContainer: Color(0xFF171717),
  surfaceContainerHigh: Color(0xFF232323),
  surfaceContainerHighest: Color(0xFF2E2E2E),
  onSurfaceVariant: Color(0xFFB9B9B9),
  outline: Color(0xFF929292),
  outlineVariant: Color(0xFF383838),
  inverseSurface: Color(0xFFEAEAEA),
  onInverseSurface: Color(0xFF151515),
  inversePrimary: Colors.black,
);

final midnightLightTheme = _midnightTheme(_lightScheme);
final midnightDarkTheme = _midnightTheme(_darkScheme);

SystemUiOverlayStyle midnightSystemOverlay(Brightness brightness) {
  final light = brightness == Brightness.light;
  return (light ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light)
      .copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
        systemStatusBarContrastEnforced: false,
      );
}

ThemeData _midnightTheme(ColorScheme scheme) {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    fontFamily: 'Inter',
  );
  final text = base.textTheme;
  return base.copyWith(
    textTheme: text.copyWith(
      headlineLarge: text.headlineLarge?.copyWith(
        fontSize: 34,
        height: 1.05,
        letterSpacing: -1.6,
        fontWeight: FontWeight.w700,
      ),
      headlineMedium: text.headlineMedium?.copyWith(
        fontSize: 29,
        height: 1.12,
        letterSpacing: -1.1,
        fontWeight: FontWeight.w700,
      ),
      titleLarge: text.titleLarge?.copyWith(
        fontSize: 21,
        letterSpacing: -.55,
        fontWeight: FontWeight.w600,
      ),
      titleMedium: text.titleMedium?.copyWith(
        fontSize: 16,
        letterSpacing: -.2,
        fontWeight: FontWeight.w600,
      ),
      bodyMedium: text.bodyMedium?.copyWith(fontSize: 14, height: 1.45),
      bodySmall: text.bodySmall?.copyWith(
        fontSize: 12,
        height: 1.35,
        color: scheme.onSurfaceVariant,
      ),
      labelSmall: text.labelSmall?.copyWith(
        fontSize: 11,
        letterSpacing: .7,
        fontWeight: FontWeight.w600,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      scrolledUnderElevation: 0,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      systemOverlayStyle: midnightSystemOverlay(scheme.brightness),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: scheme.surfaceContainer,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainer,
      hintStyle: TextStyle(color: scheme.onSurfaceVariant),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: scheme.primary),
      ),
    ),
    listTileTheme: ListTileThemeData(iconColor: scheme.onSurfaceVariant),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: scheme.surfaceContainer,
      selectedColor: scheme.primary,
      side: BorderSide(color: scheme.outlineVariant),
      shape: const StadiumBorder(),
      labelStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
      secondaryLabelStyle: TextStyle(color: scheme.onPrimary),
    ),
  );
}
