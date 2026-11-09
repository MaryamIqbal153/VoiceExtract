import 'package:flutter/material.dart';
import 'app_theme.dart';
import 'enrollment_screen.dart';

void main() {
  runApp(const VoiceExtractApp());
}

class VoiceExtractApp extends StatelessWidget {
  const VoiceExtractApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VoiceExtract',
      debugShowCheckedModeBanner: false,
      // The app's look lives in app_theme.dart. This ThemeData makes Flutter's
      // built-in pieces (dialogs, snackbars, menus, buttons, cursors) follow the
      // same light theme, so nothing falls back to the old dark defaults.
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: AppTheme.bg,
        colorScheme: const ColorScheme.light(
          primary: AppTheme.accentSolid,
          onPrimary: Colors.white,
          secondary: AppTheme.accentEnd,
          onSecondary: Colors.white,
          error: AppTheme.error,
          onError: Colors.white,
          surface: AppTheme.card,
          onSurface: AppTheme.textPrimary,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: AppTheme.bg,
          foregroundColor: AppTheme.textPrimary,
          elevation: 0,
          scrolledUnderElevation: 0,
          surfaceTintColor: Colors.transparent,
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: AppTheme.card,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          titleTextStyle: AppTheme.heading.copyWith(fontSize: 18),
          contentTextStyle: AppTheme.body,
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(foregroundColor: AppTheme.accentSolid),
        ),
        snackBarTheme: SnackBarThemeData(
          backgroundColor: AppTheme.card,
          contentTextStyle: const TextStyle(color: AppTheme.textPrimary, fontSize: 13),
          actionTextColor: AppTheme.accentSolid,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: AppTheme.border),
          ),
        ),
        progressIndicatorTheme: const ProgressIndicatorThemeData(
          color: AppTheme.accentSolid,
        ),
        textSelectionTheme: TextSelectionThemeData(
          cursorColor: AppTheme.accentSolid,
          selectionHandleColor: AppTheme.accentSolid,
          selectionColor: AppTheme.accentSolid.withValues(alpha: 0.25),
        ),
      ),
      home: const EnrollmentScreen(),
    );
  }
}