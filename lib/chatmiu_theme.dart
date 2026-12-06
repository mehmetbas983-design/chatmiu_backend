import 'package:material_ui/material_ui.dart';

abstract final class ChatmiuTheme {
  static const background = Color(0xFF19141F);
  static const panel = Color(0xFF302735);
  static const elevatedPanel = Color(0xFF3C3044);
  static const outline = Color(0xFF514258);
  static const purple = Color(0xFF7900FF);
  static const pink = Color(0xFFED32B5);
  static const accent = Color(0xFFF3A7E6);
  static const text = Color(0xFFFFF6FF);
  static const muted = Color(0xFFD6CADC);
  static const actionGradient = LinearGradient(
    colors: [purple, Color(0xFFAD187E)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: purple,
      brightness: Brightness.dark,
    ).copyWith(
      primary: accent,
      onPrimary: background,
      secondary: pink,
      surface: background,
      onSurface: text,
      onSurfaceVariant: muted,
      surfaceContainer: panel,
      surfaceContainerHigh: elevatedPanel,
      outlineVariant: outline,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        foregroundColor: text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      cardTheme: const CardThemeData(
        color: panel,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(20)),
          side: BorderSide(color: outline),
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: panel,
        hintStyle: TextStyle(color: muted),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          borderSide: BorderSide(color: outline),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
        backgroundColor: const Color(0xFF942074),
        foregroundColor: text,
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      )),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: panel,
        indicatorColor: Color(0xFF713167),
        surfaceTintColor: Colors.transparent,
        height: 66,
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: text),
        ),
      ),
    );
  }
}
