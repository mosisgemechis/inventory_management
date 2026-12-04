import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class SafeScrollBehavior extends MaterialScrollBehavior {
  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
      };
}

class AppTheme {
  /// Auth-matching constants for const contexts (e.g. const TextStyle, BoxDecoration).
  // Dark mode
  static const Color darkScaffold = Color(0xFF0A0E14);
  static const Color darkSecondary = Color(0xFF3B82F6);
  static const Color darkSurface = Color(0xFF111827);
  static const Color darkCard = Color(0xFF1F2937);
  static const Color darkField = Color(0xFF0D1A2D);
  static const Color darkFieldBorder = Color(0xFF1E3352);
  static const Color darkTextPrimary = Color(0xFFF9FAFB);
  static const Color darkTextSecondary = Color(0xFF9FB0C7);
  static const Color darkTextMuted = Color(0xFF6B7C95);
  static const Color darkBorder = Color(0xFF1F2937);
  static const Color darkButtonStart = Color(0xFF2563EB);
  static const Color darkButtonEnd = Color(0xFF3B82F6);
  static const Color darkButtonText = Color(0xFFFFFFFF);
  static const Color darkButtonShadow = Color(0x663B82F6);
  static const Color darkDanger = Color(0xFFF87171);
  static const Color darkSuccess = Color(0xFF34D399);
  static const Color darkWarning = Color(0xFFD97706);

  // Light mode
  static const Color lightScaffold = Color(0xFFF6F9FE);
  static const Color lightSecondary = Color(0xFF2563EB);
  static const Color lightSurface = Colors.white;
  static const Color lightCard = Color(0xFFFFFFFF);
  static const Color lightField = Color(0xFFF8FAFE);
  static const Color lightFieldBorder = Color(0xFFE2E8F0);
  static const Color lightTextPrimary = Color(0xFF0F172A);
  static const Color lightTextSecondary = Color(0xFF64748B);
  static const Color lightTextMuted = Color(0xFF94A3B8);
  static const Color lightBorder = Color(0xFFE2E8F0);
  static const Color lightButtonStart = Color(0xFF0B1B34);
  static const Color lightButtonEnd = Color(0xFF17304F);
  static const Color lightButtonText = Color(0xFFFFFFFF);
  static const Color lightButtonShadow = Color(0x33122A4A);
  static const Color lightDanger = Color(0xFFDC2626);
  static const Color lightSuccess = Color(0xFF059669);
  static const Color lightWarning = Color(0xFFD97706);

  static final ThemeData darkTheme = _buildDarkTheme();

  static ThemeData _buildDarkTheme() {
    return _interactionDefaults(
      ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: darkScaffold,
        colorScheme: ColorScheme.dark(
          primary: darkSecondary,
          secondary: darkSecondary,
          surface: darkSurface,
          error: darkDanger,
          onSurface: darkTextPrimary,
          // Explicit, contrast-checked neutrals: these are used by dialogs,
          // subtitles and table text all over the app. Defaults vary between
          // Flutter versions, so pin them.
          onSurfaceVariant: Color(0xFFC3CEDA),
          outline: Color(0xFF8A9AB0),
          outlineVariant: Color(0xFF2A3444),
          surfaceContainerHighest: darkCard,
        ),
        textTheme:
            GoogleFonts.outfitTextTheme(ThemeData.dark().textTheme).copyWith(
          displayLarge: const TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.bold,
              color: darkTextPrimary,
              letterSpacing: -1),
          displayMedium: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: darkTextPrimary,
              letterSpacing: -0.5),
          titleLarge: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: darkTextPrimary),
          labelLarge: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: darkTextPrimary),
          bodyLarge: const TextStyle(fontSize: 16, color: darkTextPrimary),
          bodyMedium: const TextStyle(fontSize: 14, color: darkTextSecondary),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: darkButtonStart,
            foregroundColor: darkButtonText,
            minimumSize: const Size(88, 54),
            elevation: 0,
            shadowColor: darkButtonShadow,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            textStyle: const TextStyle(
                fontSize: 16, fontWeight: FontWeight.bold, letterSpacing: 0.5),
          ),
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          color: darkCard.withOpacity(0.8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: darkBorder, width: 0.5),
          ),
          clipBehavior: Clip.antiAlias,
          margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 0),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: darkField.withOpacity(0.9),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: darkFieldBorder)),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: darkFieldBorder)),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: darkSecondary, width: 1.5)),
          labelStyle: const TextStyle(color: darkTextSecondary),
          hintStyle: const TextStyle(color: darkTextMuted),
        ),
      ),
      accent: darkSecondary,
      surface: darkSurface,
      onSurface: darkTextPrimary,
      border: darkBorder,
    );
  }

  static final ThemeData lightTheme = _buildLightTheme();

  static ThemeData _buildLightTheme() {
    return _interactionDefaults(
      ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: lightScaffold,
        colorScheme: ColorScheme.light(
          primary: lightSecondary,
          secondary: lightSecondary,
          surface: lightSurface,
          error: lightDanger,
          onSurface: lightTextPrimary,
          onSurfaceVariant: Color(0xFF51607A),
          outline: Color(0xFF64748B),
          outlineVariant: lightBorder,
          surfaceContainerHighest: Color(0xFFF1F5F9),
        ),
        textTheme:
            GoogleFonts.outfitTextTheme(ThemeData.light().textTheme).copyWith(
          displayLarge: const TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.bold,
              color: lightTextPrimary,
              letterSpacing: -1),
          displayMedium: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: lightTextPrimary,
              letterSpacing: -0.5),
          titleLarge: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: lightTextPrimary),
          bodyLarge: const TextStyle(fontSize: 16, color: lightTextPrimary),
          bodyMedium: const TextStyle(fontSize: 14, color: lightTextSecondary),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: lightButtonStart,
            foregroundColor: lightButtonText,
            minimumSize: const Size(88, 54),
            elevation: 0,
            shadowColor: lightButtonShadow,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            textStyle: const TextStyle(
                fontSize: 16, fontWeight: FontWeight.bold, letterSpacing: 0.5),
          ),
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          color: lightCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: lightBorder, width: 0.5),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: lightField,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: lightFieldBorder)),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: lightFieldBorder)),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: lightSecondary, width: 1.5)),
        ),
      ),
      accent: lightSecondary,
      surface: lightSurface,
      onSurface: lightTextPrimary,
      border: lightBorder,
    );
  }

  /// Hover / pressed / focused wash for button foreground overlays.
  static WidgetStateProperty<Color?> _hoverOverlay(Color base,
      {double strength = 0.10}) {
    return WidgetStateProperty.resolveWith<Color?>((states) {
      if (states.contains(WidgetState.pressed)) {
        return base.withValues(alpha: strength + 0.08);
      }
      if (states.contains(WidgetState.hovered)) {
        return base.withValues(alpha: strength);
      }
      if (states.contains(WidgetState.focused)) {
        return base.withValues(alpha: strength + 0.04);
      }
      return null;
    });
  }

  static final WidgetStateProperty<MouseCursor?> _clickCursor =
      WidgetStateProperty.resolveWith<MouseCursor?>((states) {
    if (states.contains(WidgetState.disabled)) {
      return SystemMouseCursors.basic;
    }
    return SystemMouseCursors.click;
  });

  /// Interaction, focus and contrast defaults shared by both themes.
  ///
  /// Everything here is behaviour that should look identical in light and dark
  /// mode:
  /// * a focus treatment that is visible on keyboard navigation,
  /// * hover feedback for desktop pointer users,
  /// * readable tooltips (they are the explanation of icon-only controls),
  /// * row hover highlighting for data tables,
  /// * 48dp tappable areas via [MaterialTapTargetSize.padded].
  static ThemeData _interactionDefaults(
    ThemeData theme, {
    required Color accent,
    required Color surface,
    required Color onSurface,
    required Color border,
  }) {
    return theme.copyWith(
      focusColor: accent.withValues(alpha: 0.32),
      hoverColor: onSurface.withValues(alpha: 0.06),
      highlightColor: onSurface.withValues(alpha: 0.10),
      splashColor: accent.withValues(alpha: 0.12),
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      // Every Material button gets the same visible pointer feedback: a hover
      // wash, a pressed wash, a click cursor and (for filled buttons) a small
      // lift. Defined once here so no screen can forget it.
      elevatedButtonTheme: ElevatedButtonThemeData(
        style:
            (theme.elevatedButtonTheme.style ?? const ButtonStyle()).copyWith(
          overlayColor: _hoverOverlay(Colors.white, strength: 0.14),
          elevation: WidgetStateProperty.resolveWith<double?>((states) {
            if (states.contains(WidgetState.disabled)) return 0;
            if (states.contains(WidgetState.hovered)) return 4;
            if (states.contains(WidgetState.pressed)) return 2;
            return 0;
          }),
          mouseCursor: _clickCursor,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: (theme.filledButtonTheme.style ?? const ButtonStyle()).copyWith(
          overlayColor: _hoverOverlay(Colors.white, strength: 0.16),
          mouseCursor: _clickCursor,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style:
            (theme.outlinedButtonTheme.style ?? const ButtonStyle()).copyWith(
          overlayColor: _hoverOverlay(accent),
          mouseCursor: _clickCursor,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: (theme.textButtonTheme.style ?? const ButtonStyle()).copyWith(
          overlayColor: _hoverOverlay(accent, strength: 0.12),
          mouseCursor: _clickCursor,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(44, 44),
          hoverColor: onSurface.withValues(alpha: 0.09),
          focusColor: accent.withValues(alpha: 0.24),
          highlightColor: onSurface.withValues(alpha: 0.12),
        ).copyWith(mouseCursor: _clickCursor),
      ),
      tooltipTheme: TooltipThemeData(
        // A tooltip must not flash the moment the pointer crosses a toolbar;
        // wait for the pointer to settle before explaining the control.
        waitDuration: const Duration(milliseconds: 1500),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: onSurface.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: TextStyle(
          fontSize: 12,
          height: 1.35,
          color: surface,
        ),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      dataTableTheme: DataTableThemeData(
        dataRowColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return accent.withValues(alpha: 0.14);
          }
          if (states.contains(WidgetState.hovered)) {
            return onSurface.withValues(alpha: 0.05);
          }
          return null;
        }),
      ),
      dialogTheme: DialogThemeData(
        surfaceTintColor: Colors.transparent,
        backgroundColor: surface,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        surfaceTintColor: Colors.transparent,
        backgroundColor: surface,
      ),
    );
  }
}
