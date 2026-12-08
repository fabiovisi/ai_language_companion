// Padrão visual do app: nome, cores, fonte, tamanhos e espaçamentos.
// Todas as telas usam estes valores, para o app ter uma cara só.
import 'package:flutter/material.dart';

/// Nome do app (provisório).
abstract final class Brand {
  static const name = 'Prosa';
  static const tagline = 'Converse para aprender outro idioma';
  static const font = 'PlusJakartaSans';
}

/// Paleta (tema escuro).
abstract final class AppColors {
  // Fundos, do mais fundo ao mais alto.
  static const background = Color(0xFF080C14);
  static const backgroundTop = Color(0xFF111827);
  static const surface = Color(0xFF141B29); // cartões
  static const surfaceHigh = Color(0xFF1B2434); // balões, campos
  static const border = Color(0x1AFFFFFF);

  // Texto.
  static const text = Color(0xFFEDEFF5);
  static const textMuted = Color(0xFF8A93A6);
  static const textFaint = Color(0xFF5C6478);

  // Marca: o violeta da IA falando, com um verde-água de apoio.
  static const primary = Color(0xFF8B7CFF);
  static const primaryDeep = Color(0xFF5B3FC4);
  static const secondary = Color(0xFF2DD4BF);

  // Estados da aula (mesmas cores do organismo e do contorno).
  static const listening = Color(0xFF2DD4BF);
  static const speaking = Color(0xFF8B7CFF);
  static const processing = Color(0xFFFFB547);
  static const correction = Color(0xFFFF8A4C);
  static const paused = Color(0xFF7D8599);
  static const interval = Color(0xFF5FA8FF);
  static const error = Color(0xFFFF5C6C);
  static const help = Color(0xFF5FA8FF);
  static const summary = Color(0xFFC08BFF);

  /// Degradê da marca (botão principal, balões do aluno).
  static const brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF5B5BE6), Color(0xFF7A45D6)],
  );

  /// Fundo das telas.
  static const screenGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [backgroundTop, background],
  );
}

/// Espaçamentos (múltiplos de 4).
abstract final class Space {
  static const xs = 4.0;
  static const s = 8.0;
  static const m = 12.0;
  static const l = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
}

/// Cantos arredondados.
abstract final class Radii {
  static const s = 10.0;
  static const m = 16.0;
  static const l = 22.0;
  static const pill = 999.0;
}

/// Tamanhos de texto.
abstract final class AppText {
  static const display = TextStyle(
      fontSize: 30, fontWeight: FontWeight.w800, height: 1.15,
      letterSpacing: -0.6, color: AppColors.text);
  static const title = TextStyle(
      fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.2,
      color: AppColors.text);
  static const subtitle = TextStyle(
      fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.text);
  static const body = TextStyle(
      fontSize: 15.5, fontWeight: FontWeight.w400, height: 1.45,
      color: AppColors.text);
  static const caption = TextStyle(
      fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.textMuted);
  static const label = TextStyle(
      fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.2,
      color: AppColors.textMuted);
}

/// Tema do app inteiro.
ThemeData buildAppTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    brightness: Brightness.dark,
  ).copyWith(
    primary: AppColors.primary,
    secondary: AppColors.secondary,
    surface: AppColors.surface,
    onSurface: AppColors.text,
    error: AppColors.error,
  );
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    fontFamily: Brand.font,
    scaffoldBackgroundColor: AppColors.background,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
        bodyColor: AppColors.text, displayColor: AppColors.text),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: AppColors.text,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
          fontFamily: Brand.font,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: AppColors.text),
    ),
    cardTheme: CardThemeData(
      color: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.m),
        side: const BorderSide(color: AppColors.border),
      ),
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: AppColors.primary,
      textColor: AppColors.text,
      contentPadding: EdgeInsets.symmetric(horizontal: Space.l),
    ),
    dividerTheme: const DividerThemeData(color: AppColors.border, space: 1),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: AppColors.textFaint,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.l))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.l)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.surfaceHigh,
      contentTextStyle: const TextStyle(
          fontFamily: Brand.font, color: AppColors.text, fontSize: 14),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.m)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? Colors.white : AppColors.textMuted),
      trackColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected)
              ? AppColors.primary
              : AppColors.surfaceHigh),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.primary,
        textStyle: const TextStyle(
            fontFamily: Brand.font, fontWeight: FontWeight.w600),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.pill)),
        textStyle: const TextStyle(
            fontFamily: Brand.font, fontWeight: FontWeight.w700),
      ),
    ),
    progressIndicatorTheme:
        const ProgressIndicatorThemeData(color: AppColors.primary),
  );
}
