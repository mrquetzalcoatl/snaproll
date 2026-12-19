import 'package:flutter/material.dart';

/// Paleta de SnapRoll, alineada con el tema de trabajador del sitio web.
class SrColors {
  SrColors._();

  static const Color ink = Color(0xFF0A0F10);
  static const Color ink2 = Color(0xFF0F191B);
  static const Color ink3 = Color(0xFF142326);
  static const Color cyan = Color(0xFF00DBE9);
  static const Color cyanDark = Color(0xFF00B8DB);
  static const Color teal = Color(0xFF006B75);
  static const Color tealDark = Color(0xFF04545C);
  static const Color orange = Color(0xFFE66239);
  static const Color orangeDark = Color(0xFFCF4F28);

  static const Color bg = Color(0xFFEDF3F2);
  static const Color surface2 = Color(0xFFF3F8F7);
  static const Color surface3 = Color(0xFFE3ECEA);
  static const Color card = Colors.white;
  static const Color line = Color(0xFFE0E8E7);
  static const Color borderStrong = Color(0xFFC8D7D5);
  static const Color text = Color(0xFF111D1E);
  static const Color muted = Color(0xFF647574);
  static const Color mutedSoft = Color(0xFF93A3A2);
  static const Color success = Color(0xFF15803D);
  static const Color warning = Color(0xFFB45309);
  static const Color danger = Color(0xFFDC2626);
  static const Color info = Color(0xFF2563EB);
  static const Color violet = Color(0xFF7C3AED);

  /* Fondos suaves por tono (equivalentes a los *-soft del CSS). */
  static const Color orangeSoft = Color(0xFFFDEDE7);
  static const Color tealSoft = Color(0xFFE2F2F1);
  static const Color infoSoft = Color(0xFFE8EFFD);
  static const Color successSoft = Color(0xFFE6F4EA);
  static const Color warningSoft = Color(0xFFFBF0DF);
  static const Color dangerSoft = Color(0xFFFCE9E9);

  /* Héroe oscuro del trabajador. */
  static const Color heroStart = Color(0xFF062E33);
  static const Color heroMid = Color(0xFF075A62);
  static const Color heroEnd = Color(0xFF0A7D85);

  static const LinearGradient heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [heroStart, heroMid, heroEnd],
  );

  static const LinearGradient warmGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [orange, Color(0xFFF08A5D)],
  );
}

ThemeData buildSrTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    fontFamily: 'Poppins',
  );

  final scheme =
      ColorScheme.fromSeed(
        seedColor: SrColors.orange,
        brightness: Brightness.light,
      ).copyWith(
        primary: SrColors.orange,
        onPrimary: Colors.white,
        secondary: SrColors.teal,
        onSecondary: Colors.white,
        surface: Colors.white,
        onSurface: SrColors.text,
        error: SrColors.danger,
      );

  final textTheme = base.textTheme.apply(
    fontFamily: 'Poppins',
    bodyColor: SrColors.text,
    displayColor: SrColors.text,
  );

  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: SrColors.bg,
    splashFactory: InkSparkle.splashFactory,
    textTheme: textTheme,
    appBarTheme: const AppBarTheme(
      backgroundColor: SrColors.bg,
      foregroundColor: SrColors.text,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: 'Poppins',
        color: SrColors.text,
        fontSize: 17,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: SrColors.surface2,
      contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
      hintStyle: TextStyle(
        color: SrColors.mutedSoft.withValues(alpha: 0.92),
        fontWeight: FontWeight.w400,
        fontSize: 13,
      ),
      labelStyle: const TextStyle(color: SrColors.muted, fontSize: 13),
      prefixIconColor: SrColors.muted,
      suffixIconColor: SrColors.muted,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: SrColors.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: SrColors.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: SrColors.orange, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: SrColors.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: SrColors.danger, width: 1.6),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: SrColors.orange,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(50),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(
          fontFamily: 'Poppins',
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: SrColors.text,
        backgroundColor: Colors.white,
        minimumSize: const Size.fromHeight(48),
        side: const BorderSide(color: SrColors.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(
          fontFamily: 'Poppins',
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: SrColors.orange,
        textStyle: const TextStyle(
          fontFamily: 'Poppins',
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: Colors.white,
      side: const BorderSide(color: SrColors.line),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      labelStyle: const TextStyle(
        fontFamily: 'Poppins',
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: SrColors.muted,
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: SrColors.line,
      thickness: 1,
      space: 1,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: SrColors.ink2,
      contentTextStyle: const TextStyle(
        fontFamily: 'Poppins',
        color: Colors.white,
        fontSize: 13,
      ),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titleTextStyle: const TextStyle(
        fontFamily: 'Poppins',
        fontSize: 17,
        fontWeight: FontWeight.w700,
        color: SrColors.text,
      ),
      contentTextStyle: const TextStyle(
        fontFamily: 'Poppins',
        fontSize: 13,
        height: 1.45,
        color: SrColors.muted,
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: SrColors.orange,
    ),
  );
}

Color statusColor(String status) {
  switch (status) {
    case 'aprobada':
    case 'finalizada':
      return SrColors.success;
    case 'en_proceso':
      return SrColors.orange;
    case 'enviada':
      return SrColors.teal;
    case 'en_revision':
      return SrColors.warning;
    case 'no_completada':
      return SrColors.danger;
    case 'asignada':
      return SrColors.info;
    default:
      return SrColors.muted;
  }
}

Color statusSoft(String status) {
  switch (status) {
    case 'aprobada':
    case 'finalizada':
      return SrColors.successSoft;
    case 'en_proceso':
      return SrColors.orangeSoft;
    case 'enviada':
      return SrColors.tealSoft;
    case 'en_revision':
      return SrColors.warningSoft;
    case 'no_completada':
      return SrColors.dangerSoft;
    case 'asignada':
      return SrColors.infoSoft;
    default:
      return SrColors.surface2;
  }
}

Color priorityColor(String priority) {
  switch (priority) {
    case 'Alta':
      return SrColors.danger;
    case 'Media':
      return SrColors.warning;
    default:
      return SrColors.muted;
  }
}

IconData typeIcon(String type) {
  switch (type) {
    case 'camaras':
      return Icons.videocam_rounded;
    case 'redes':
      return Icons.router_rounded;
    case 'servicio':
      return Icons.build_rounded;
    default:
      return Icons.assignment_rounded;
  }
}

Color typeColor(String type) {
  switch (type) {
    case 'camaras':
      return SrColors.violet;
    case 'redes':
      return SrColors.teal;
    case 'servicio':
      return SrColors.orange;
    default:
      return SrColors.info;
  }
}
