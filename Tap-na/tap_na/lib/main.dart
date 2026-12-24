import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'package:posthog_flutter/posthog_flutter.dart';

import 'core/app_constants.dart';
import 'core/services/posthog_analytics.dart';
import 'features/auth/session_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await HomeWidget.setAppGroupId(AppConstants.appGroupId);
  } catch (_) {}
  await PosthogAnalytics.start();
  runApp(const TapNaApp());
}

class TapNaApp extends StatelessWidget {
  const TapNaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return PostHogWidget(
      child: MaterialApp(
        title: AppConstants.appName,
        debugShowCheckedModeBanner: false,
        themeMode: ThemeMode.system,
        theme: _tapNaTheme(Brightness.light),
        darkTheme: _tapNaTheme(Brightness.dark),
        navigatorObservers: [PosthogObserver()],
        home: const SessionGate(),
      ),
    );
  }
}

ThemeData _tapNaTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final bg = dark ? AppConstants.bg : AppConstants.lightBg;
  final text = dark ? Colors.white : AppConstants.lightText;
  final muted = dark ? AppConstants.textSecondary : AppConstants.lightTextSecondary;
  final border = dark ? AppConstants.border : AppConstants.lightBorder;
  final buttonBg = dark ? Colors.white : AppConstants.ink;
  final buttonFg = dark ? Colors.black : Colors.white;
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    scaffoldBackgroundColor: bg,
    colorScheme: dark
        ? const ColorScheme.dark(
            surface: AppConstants.bg,
            primary: Colors.white,
            onPrimary: Colors.black,
            secondary: AppConstants.textSecondary,
          )
        : const ColorScheme.light(
            surface: AppConstants.lightBg,
            primary: AppConstants.lightText,
            onPrimary: Colors.white,
            secondary: AppConstants.lightTextSecondary,
          ),
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: text,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: buttonBg,
        foregroundColor: buttonFg,
        disabledBackgroundColor: dark ? const Color(0xFF3F3F46) : const Color(0xFFD4D4D8),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: text,
        side: BorderSide(color: border),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: text),
    ),
    iconTheme: IconThemeData(color: text),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return buttonBg;
        return Colors.transparent;
      }),
      checkColor: WidgetStateProperty.all(buttonFg),
      side: BorderSide(color: muted),
    ),
  );
}
