import 'package:flutter/material.dart';

/// NP4 visual language: a deep-space dark surface with a single emerald
/// accent. One accent, quiet neutrals — a privacy tool should feel calm and
/// precise, not decorated.
class Np4Colors {
  static const bg = Color(0xFF080D18);
  static const surface = Color(0xFF101827);
  static const surfaceHigh = Color(0xFF172235);
  static const surfaceElevated = Color(0xFF1D2A42);
  static const border = Color(0xFF25344D);

  static const accent = Color(0xFF34D399);
  static const accentContainer = Color(0xFF102C21);
  static const onAccent = Color(0xFF041A13);

  static const textPrimary = Color(0xFFF1F4FA);
  static const textMuted = Color(0xFFA4AEC2);
  static const textFaint = Color(0xFF7C889E);

  static const warn = Color(0xFFF3B94D);
  static const warnContainer = Color(0xFF322913);
  static const danger = Color(0xFFF0716E);
}

ThemeData buildNp4Theme() {
  const scheme = ColorScheme.dark(
    primary: Np4Colors.accent,
    onPrimary: Np4Colors.onAccent,
    primaryContainer: Np4Colors.accentContainer,
    onPrimaryContainer: Np4Colors.accent,
    secondary: Np4Colors.accent,
    surface: Np4Colors.surface,
    onSurface: Np4Colors.textPrimary,
    surfaceContainerHighest: Np4Colors.surfaceHigh,
    onSurfaceVariant: Np4Colors.textMuted,
    outline: Np4Colors.border,
    outlineVariant: Np4Colors.border,
    error: Np4Colors.danger,
  );

  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Np4Colors.bg,
    fontFamilyFallback: const [
      'PingFang SC',
      'Noto Sans SC',
      'Microsoft YaHei'
    ],
  );

  return base.copyWith(
    appBarTheme: const AppBarTheme(
      backgroundColor: Np4Colors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: Np4Colors.textPrimary,
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Np4Colors.surfaceHigh,
      hintStyle: const TextStyle(color: Np4Colors.textFaint),
      labelStyle: const TextStyle(color: Np4Colors.textMuted),
      helperStyle: const TextStyle(color: Np4Colors.textFaint, fontSize: 11.5),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Np4Colors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Np4Colors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Np4Colors.accent, width: 1.4),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Np4Colors.border),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Np4Colors.accent,
        foregroundColor: Np4Colors.onAccent,
        disabledBackgroundColor: Np4Colors.surfaceHigh,
        disabledForegroundColor: Np4Colors.textFaint,
        minimumSize: const Size.fromHeight(50),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: Np4Colors.accent,
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: Np4Colors.textMuted),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: Np4Colors.accent,
      selectionColor: Np4Colors.accent.withValues(alpha: 0.30),
      selectionHandleColor: Np4Colors.accent,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Np4Colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Np4Colors.border),
      ),
      titleTextStyle: const TextStyle(
        color: Np4Colors.textPrimary,
        fontSize: 17,
        fontWeight: FontWeight.w600,
      ),
      contentTextStyle: const TextStyle(
        color: Np4Colors.textMuted,
        fontSize: 14.5,
        height: 1.5,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Np4Colors.surfaceHigh,
      contentTextStyle: const TextStyle(color: Np4Colors.textPrimary),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Np4Colors.surface,
      modalBackgroundColor: Np4Colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      showDragHandle: true,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Np4Colors.surface,
      surfaceTintColor: Colors.transparent,
      textStyle: const TextStyle(
        color: Np4Colors.textPrimary,
        fontSize: 13.5,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Np4Colors.border),
      ),
    ),
    dividerTheme: const DividerThemeData(color: Np4Colors.border, thickness: 1),
  );
}
