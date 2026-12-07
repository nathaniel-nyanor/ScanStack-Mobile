import 'package:material_ui/material_ui.dart';

class ScanStackColors {
  ScanStackColors._();

  static const Color bg = Color(0xFFECEAE4);
  static const Color surface = Color(0xFFF7F5F0);
  static const Color surfaceElevated = Color(0xFFFFFDF8);
  static const Color ink = Color(0xFF1C1B18);
  static const Color muted = Color(0xFF6B675E);
  static const Color line = Color(0xFFD8D4CB);
  static const Color accent = Color(0xFF2F6FED);
  static const Color danger = Color(0xFFC23B2E);
  static const Color thumbPlaceholder = Color(0xFFDDD8CE);
}

ThemeData buildScanStackTheme() {
  const colorScheme = ColorScheme.light(
    primary: ScanStackColors.accent,
    onPrimary: Colors.white,
    secondary: ScanStackColors.ink,
    onSecondary: Colors.white,
    error: ScanStackColors.danger,
    onError: Colors.white,
    surface: ScanStackColors.surface,
    onSurface: ScanStackColors.ink,
    surfaceContainerLowest: ScanStackColors.surfaceElevated,
    surfaceContainerLow: ScanStackColors.surface,
    surfaceContainer: ScanStackColors.surface,
    surfaceContainerHigh: ScanStackColors.bg,
    outline: ScanStackColors.line,
    outlineVariant: ScanStackColors.line,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: ScanStackColors.bg,
    appBarTheme: const AppBarTheme(
      backgroundColor: ScanStackColors.surface,
      foregroundColor: ScanStackColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        color: ScanStackColors.ink,
        fontSize: 18,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: ScanStackColors.line,
      thickness: 1,
      space: 1,
    ),
    cardTheme: CardThemeData(
      color: ScanStackColors.surfaceElevated,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: ScanStackColors.line),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: ScanStackColors.surfaceElevated,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: ScanStackColors.line),
      ),
      titleTextStyle: const TextStyle(
        color: ScanStackColors.ink,
        fontSize: 18,
        fontWeight: FontWeight.w600,
      ),
      contentTextStyle: const TextStyle(
        color: ScanStackColors.muted,
        fontSize: 14,
        height: 1.4,
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: ScanStackColors.surfaceElevated,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: ScanStackColors.accent,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: ScanStackColors.surfaceElevated,
        foregroundColor: ScanStackColors.ink,
        side: const BorderSide(color: ScanStackColors.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        textStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 14),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: ScanStackColors.ink,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: ScanStackColors.surfaceElevated,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: ScanStackColors.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: ScanStackColors.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: ScanStackColors.accent, width: 1.5),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: ScanStackColors.ink,
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
  );
}
