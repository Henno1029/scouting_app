import 'package:flutter/material.dart';

class AppTheme {
  static const Color scoutingBlue = Color(0xFF003F87);
  static const Color scoutingDarkBlue = Color(0xFF003366);
  static const Color scoutingPaleBlue = Color(0xFF9AB3D5);
  static const Color scoutingRed = Color(0xFFCE1126);
  static const Color scoutingTan = Color(0xFFD6CEBD);
  static const Color scoutingLightTan = Color(0xFFE9E9E4);
  static const Color scoutingDarkTan = Color(0xFFAD9D7B);
  static const Color scoutingWarmGray = Color(0xFF515354);
  static const Color scoutingDarkGrey = Color(0xFF232528);
  static const Color scoutingOlive = Color(0xFF243E2C);
  static const Color scoutingYellow = Color(0xFFFFCC00);

  /// One color per kind of event, used in the app, the monthly email and the
  /// year calendar PDF alike, so every place matches. They are all very
  /// different, so they are easy to tell apart.
  static const Map<String, Color> _eventTypeColors = {
    'meeting': Color(0xFF6FAEFF), // blue
    'campout': Color(0xFF4CC45A), // green
    'camping': Color(0xFF4CC45A), // green
    'plc': Color(0xFFB98AE6), // purple
    'committee': Color(0xFF4FE8E8), // cyan
    'roundtable': Color(0xFFFF9033), // orange
    'councilactivity': Color(0xFFF66CEE), // magenta
    'oa': Color(0xFFFFE31A), // yellow
    'holiday': Color(0xFFFF6066), // red
    'specialevent': Color(0xFF26B5A0), // teal
    'event': Color(0xFFB5A642), // olive gold
    'courtofhonor': Color(0xFFC2F51F), // lime
    'elections': Color(0xFFFFC2C2), // pink
    'nomeeting': Color(0xFFA8A8A8), // grey
    'serviceproject': Color(0xFF7A6FF0), // indigo
    'advancement': Color(0xFFFFDAB0), // peach
    'swim': Color(0xFFADFFC9), // mint
  };

  /// Any other kind of event is a general event: olive gold.
  static const Color _eventTypeFallback = Color(0xFFB5A642);

  static Color eventTypeColor(String type) {
    final normalized = type.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    return _eventTypeColors[normalized] ?? _eventTypeFallback;
  }

  static ThemeData build() {
    final colorScheme =
        ColorScheme.fromSeed(
          seedColor: scoutingBlue,
          brightness: Brightness.light,
        ).copyWith(
          primary: scoutingBlue,
          onPrimary: Colors.white,
          primaryContainer: scoutingPaleBlue,
          onPrimaryContainer: scoutingDarkBlue,
          secondary: scoutingRed,
          onSecondary: Colors.white,
          secondaryContainer: scoutingLightTan,
          onSecondaryContainer: scoutingDarkBlue,
          tertiary: scoutingOlive,
          onTertiary: Colors.white,
          surface: scoutingLightTan,
          onSurface: scoutingDarkGrey,
          outline: scoutingDarkTan,
          outlineVariant: scoutingTan,
        );

    final base = ThemeData(
      useMaterial3: true,
      // Bundled with the app, so text doesn't need Google Fonts to load.
      fontFamily: 'Roboto',
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scoutingLightTan,
    );

    return base.copyWith(
      appBarTheme: const AppBarTheme(
        backgroundColor: scoutingDarkBlue,
        foregroundColor: Colors.white,
        centerTitle: true,
        toolbarTextStyle: TextStyle(
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.bold,
        ),
        titleTextStyle: TextStyle(
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.bold,
        ),
      ),
      cardTheme: const CardThemeData(
        color: Colors.white,
        elevation: 1,
        margin: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: scoutingBlue,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: scoutingBlue),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: scoutingBlue,
          side: const BorderSide(color: scoutingBlue),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: scoutingRed,
        foregroundColor: Colors.white,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: scoutingPaleBlue),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: scoutingPaleBlue),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: scoutingBlue, width: 2),
        ),
      ),
      listTileTheme: const ListTileThemeData(
        textColor: scoutingDarkGrey,
        iconColor: scoutingBlue,
      ),
      dividerTheme: const DividerThemeData(color: scoutingTan),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: scoutingDarkBlue,
        contentTextStyle: TextStyle(color: Colors.white),
      ),
      navigationBarTheme: NavigationBarThemeData(
        indicatorColor: scoutingPaleBlue,
        labelTextStyle: WidgetStateProperty.all(
          const TextStyle(color: scoutingDarkBlue, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
