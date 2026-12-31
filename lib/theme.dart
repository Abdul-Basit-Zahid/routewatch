// Colours and shapes: yellow and white with dark text, with very round corners.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'data.dart';

const ink = Color(0xFF111111);
const yellow = Color(0xFFFBB900);
const way = Color(0xFF3D6BFF); // the rider's own way on a map
const good = Color(0xFF1B7F4B);
const bad = Color(0xFFB3261E);
const muted = Color(0xFF7A7A7A);
const canvas = Color(0xFFF1F1F1);
const line = Color(0xFFE7E7E7);

extension RouteLook on BusRoute {
  Color get color => Color(paint);
  IconData get icon => van ? Icons.airport_shuttle : Icons.directions_bus;
}

/// The phone's own bars stay light, whatever the phone's dark mode says.
const lightBars = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemNavigationBarColor: Colors.white,
  systemNavigationBarIconBrightness: Brightness.dark,
);

ThemeData appTheme() {
  final colors = ColorScheme.fromSeed(seedColor: yellow).copyWith(
    primary: ink,
    onPrimary: Colors.white,
    secondaryContainer: yellow,
    onSecondaryContainer: ink,
    surface: canvas,
  );
  const pill = StadiumBorder();
  const round = BorderRadius.all(Radius.circular(24));
  const field = OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(28)), borderSide: BorderSide.none);
  return ThemeData(
    colorScheme: colors,
    scaffoldBackgroundColor: canvas,
    appBarTheme: const AppBarTheme(
      backgroundColor: canvas,
      centerTitle: true,
      scrolledUnderElevation: 0,
      systemOverlayStyle: lightBars,
      titleTextStyle: TextStyle(color: ink, fontSize: 20, fontWeight: FontWeight.w700),
    ),
    cardTheme: const CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: round),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: yellow,
        foregroundColor: ink,
        minimumSize: const Size(64, 52),
        shape: pill,
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: const Size(64, 52), shape: pill, backgroundColor: Colors.white),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: field,
      enabledBorder: field,
    ),
    chipTheme: const ChipThemeData(backgroundColor: Colors.white, side: BorderSide(color: line), shape: pill),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? yellow : null),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: yellow),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Colors.white,
      contentTextStyle: TextStyle(color: ink),
      shape: RoundedRectangleBorder(borderRadius: round),
    ),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: Colors.white),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      indicatorColor: yellow,
      height: 68,
    ),
  );
}
