import 'package:flutter/material.dart';

/// Design tokens for 0x9POS: airy white cards on a cool canvas, midnight ink
/// for primary action and navigation, and disciplined semantic accents.
class AppColors {
  const AppColors._();

  static const Color canvas = Color(0xFFF8F9FA);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color ink = Color(0xFF151A23);
  static const Color inkSoft = Color(0xFF475467);
  static const Color muted = Color(0xFF667085);
  static const Color border = Color(0xFFE6E8EC);
  static const Color borderStrong = Color(0xFFD5D9DF);
  static const Color slateTint = Color(0xFFF2F4F7);

  static const Color green = Color(0xFF12B76A);
  static const Color greenInk = Color(0xFF067647);
  static const Color greenTint = Color(0xFFECFDF3);

  static const Color red = Color(0xFFE5484D);
  static const Color redInk = Color(0xFFB42318);
  static const Color redTint = Color(0xFFFEF3F2);

  static const Color amber = Color(0xFFF79009);
  static const Color amberInk = Color(0xFFB54708);
  static const Color amberTint = Color(0xFFFFFAEB);

  static const Color blue = Color(0xFF2E90FA);
  static const Color blueInk = Color(0xFF175CD3);
  static const Color blueTint = Color(0xFFEFF8FF);

  static const Color purple = Color(0xFF7A5AF8);
  static const Color purpleInk = Color(0xFF5925DC);
  static const Color purpleTint = Color(0xFFF4F3FF);
}

enum StatusTone { neutral, green, red, amber, blue, purple }

class ToneColors {
  const ToneColors(this.background, this.foreground);

  final Color background;
  final Color foreground;

  static ToneColors of(StatusTone tone) {
    switch (tone) {
      case StatusTone.neutral:
        return const ToneColors(AppColors.slateTint, AppColors.inkSoft);
      case StatusTone.green:
        return const ToneColors(AppColors.greenTint, AppColors.greenInk);
      case StatusTone.red:
        return const ToneColors(AppColors.redTint, AppColors.redInk);
      case StatusTone.amber:
        return const ToneColors(AppColors.amberTint, AppColors.amberInk);
      case StatusTone.blue:
        return const ToneColors(AppColors.blueTint, AppColors.blueInk);
      case StatusTone.purple:
        return const ToneColors(AppColors.purpleTint, AppColors.purpleInk);
    }
  }
}

StatusTone toneForStageColor(String color) {
  switch (color) {
    case 'green':
      return StatusTone.green;
    case 'red':
      return StatusTone.red;
    case 'amber':
      return StatusTone.amber;
    case 'blue':
      return StatusTone.blue;
    case 'purple':
      return StatusTone.purple;
    default:
      return StatusTone.neutral;
  }
}

Color colorFromHex(String hex, {Color fallback = AppColors.ink}) {
  final cleaned = hex.replaceFirst('#', '').trim();
  if (cleaned.length != 6) return fallback;
  final value = int.tryParse(cleaned, radix: 16);
  if (value == null) return fallback;
  return Color(0xFF000000 | value);
}

class AppTheme {
  const AppTheme._();

  static ThemeData get light {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: AppColors.canvas,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.ink,
        brightness: Brightness.light,
      ).copyWith(
        primary: AppColors.ink,
        onPrimary: Colors.white,
        secondary: AppColors.green,
        onSecondary: Colors.white,
        surface: AppColors.surface,
        onSurface: AppColors.ink,
        error: AppColors.red,
        onError: Colors.white,
        outline: AppColors.border,
        outlineVariant: AppColors.slateTint,
      ),
      splashFactory: InkRipple.splashFactory,
    );

    final textTheme = base.textTheme
        .apply(bodyColor: AppColors.ink, displayColor: AppColors.ink)
        .copyWith(
          headlineMedium: base.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.8,
            height: 1.15,
          ),
          headlineSmall: base.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
          ),
          titleLarge: base.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
          ),
          titleMedium: base.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
          bodyLarge: base.textTheme.bodyLarge?.copyWith(height: 1.45),
          bodyMedium: base.textTheme.bodyMedium?.copyWith(height: 1.45),
          labelLarge: base.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        );

    return base.copyWith(
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        toolbarHeight: 68,
        titleTextStyle: const TextStyle(
          color: AppColors.ink,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
        iconTheme: const IconThemeData(color: AppColors.ink, size: 22),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.slateTint,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        hintStyle: const TextStyle(color: AppColors.muted, fontSize: 14),
        labelStyle: const TextStyle(color: AppColors.inkSoft, fontSize: 14),
        floatingLabelStyle: const TextStyle(color: AppColors.ink, fontSize: 14),
        errorStyle: const TextStyle(color: AppColors.redInk, fontSize: 12),
        prefixIconColor: AppColors.muted,
        suffixIconColor: AppColors.muted,
        border: _inputBorder(AppColors.border, 1),
        enabledBorder: _inputBorder(AppColors.border, 1),
        focusedBorder: _inputBorder(AppColors.ink, 1.6),
        errorBorder: _inputBorder(AppColors.red, 1.2),
        focusedErrorBorder: _inputBorder(AppColors.red, 1.6),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.ink,
          foregroundColor: Colors.white,
          disabledBackgroundColor: AppColors.borderStrong,
          disabledForegroundColor: Colors.white,
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.ink,
          backgroundColor: AppColors.surface,
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          side: const BorderSide(color: AppColors.borderStrong),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.ink,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.border,
        thickness: 1,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.ink,
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14),
        behavior: SnackBarBehavior.floating,
        elevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.ink,
        linearTrackColor: AppColors.slateTint,
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return AppColors.ink;
          return Colors.transparent;
        }),
        checkColor: const WidgetStatePropertyAll(Colors.white),
        side: const BorderSide(color: AppColors.borderStrong, width: 1.4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          return Colors.white;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return AppColors.ink;
          return AppColors.borderStrong;
        }),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    );
  }

  static OutlineInputBorder _inputBorder(Color color, double width) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: color, width: width),
    );
  }
}
