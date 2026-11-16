import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'connect.dart';
import 'home.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(statusBarColor: Colors.transparent, systemNavigationBarColor: Colors.transparent),
  );
  await Api.restore();
  runApp(const FramesApp());
}

ThemeData _theme(Brightness b) {
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF1A73E8), brightness: b);
  final base = ThemeData(brightness: b, fontFamily: 'Parkinsans').textTheme;
  // Parkinsans is a variable font: each style's weight goes on the wght axis
  TextStyle? weighted(TextStyle? s) =>
      s?.copyWith(fontVariations: [FontVariation('wght', (s.fontWeight ?? FontWeight.w400).value.toDouble())]);
  return ThemeData(
    colorScheme: scheme,
    fontFamily: 'Parkinsans',
    textTheme: TextTheme(
      displayLarge: weighted(base.displayLarge),
      displayMedium: weighted(base.displayMedium),
      displaySmall: weighted(base.displaySmall),
      headlineLarge: weighted(base.headlineLarge),
      headlineMedium: weighted(base.headlineMedium),
      headlineSmall: weighted(base.headlineSmall),
      titleLarge: weighted(base.titleLarge),
      titleMedium: weighted(base.titleMedium),
      titleSmall: weighted(base.titleSmall),
      bodyLarge: weighted(base.bodyLarge),
      bodyMedium: weighted(base.bodyMedium),
      bodySmall: weighted(base.bodySmall),
      labelLarge: weighted(base.labelLarge),
      labelMedium: weighted(base.labelMedium),
      labelSmall: weighted(base.labelSmall),
    ),
    scaffoldBackgroundColor: scheme.surface,
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainer,
      indicatorColor: scheme.secondaryContainer,
      height: 68,
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: PredictiveBackPageTransitionsBuilder()},
    ),
  );
}

class FramesApp extends StatefulWidget {
  const FramesApp({super.key});
  @override
  State<FramesApp> createState() => _FramesAppState();
}

class _FramesAppState extends State<FramesApp> {
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: Settings.theme,
    builder: (context, mode, _) => MaterialApp(
      themeMode: mode,
      title: 'Frames',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 450),
        switchInCurve: Curves.easeOutCubic,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: ScaleTransition(scale: Tween(begin: 0.96, end: 1.0).animate(anim), child: child),
        ),
        child: !Api.active
            ? ConnectPage(key: const ValueKey('connect'), onConnected: () => setState(() {}))
            : HomePage(key: ValueKey(Api.current), onDisconnect: () => setState(() {})),
      ),
    ),
  );
}
