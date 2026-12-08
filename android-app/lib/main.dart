import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'connect.dart';
import 'home.dart';
import 'motion.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(statusBarColor: Colors.transparent, systemNavigationBarColor: Colors.transparent),
  );
  await Api.restore();
  runApp(const FramesApp());
}

// "Mat board" tokens, shared with the web UI (docs/superpowers/specs/2026-12-08-frames-redesign.md)
const _light = {
  'chrome': Color(0xFFF3F1ED),
  'surface': Color(0xFFFDFCFA),
  'surfaceContainer': Color(0xFFEAE7E2),
  'surfaceContainerHigh': Color(0xFFD9D4CD),
  'outlineVariant': Color(0xFFD9D4CD),
  'outline': Color(0xFF8A847C),
  'onSurface': Color(0xFF1C1B19),
  'onSurfaceVariant': Color(0xFF57534D),
  'primary': Color(0xFF4A44C6),
  'onPrimary': Color(0xFFFFFFFF),
  'primaryContainer': Color(0xFFE4E1FF),
  'onPrimaryContainer': Color(0xFF1A1466),
  'inversePrimary': Color(0xFFC3C0FF),
  'error': Color(0xFFB3261E),
  'onError': Color(0xFFFFFFFF),
  'errorContainer': Color(0xFFF9DEDC),
  'onErrorContainer': Color(0xFF410E0B),
  'success': Color(0xFF1E6B3A),
  'warning': Color(0xFF8A5300),
};

const _dark = {
  'chrome': Color(0xFF1B1A18),
  'surface': Color(0xFF121110),
  'surfaceContainer': Color(0xFF22201E),
  'surfaceContainerHigh': Color(0xFF2A2825),
  'outlineVariant': Color(0xFF3A3733),
  'outline': Color(0xFF8F8981),
  'onSurface': Color(0xFFECE9E4),
  'onSurfaceVariant': Color(0xFFB4AEA6),
  'primary': Color(0xFFC3C0FF),
  'onPrimary': Color(0xFF221C8A),
  'primaryContainer': Color(0xFF3A34B0),
  'onPrimaryContainer': Color(0xFFE4E1FF),
  'inversePrimary': Color(0xFF4A44C6),
  'error': Color(0xFFF2B8B5),
  'onError': Color(0xFF601410),
  'errorContainer': Color(0xFF8C1D18),
  'onErrorContainer': Color(0xFFF9DEDC),
  'success': Color(0xFF8FD6A3),
  'warning': Color(0xFFF5C16C),
};

/// Success and warning, the two roles ColorScheme lacks.
class FramesColors extends ThemeExtension<FramesColors> {
  const FramesColors({required this.success, required this.warning});
  final Color success;
  final Color warning;

  static FramesColors of(BuildContext context) => Theme.of(context).extension<FramesColors>()!;

  @override
  FramesColors copyWith({Color? success, Color? warning}) =>
      FramesColors(success: success ?? this.success, warning: warning ?? this.warning);

  @override
  FramesColors lerp(FramesColors? other, double t) => other == null
      ? this
      : FramesColors(success: Color.lerp(success, other.success, t)!, warning: Color.lerp(warning, other.warning, t)!);
}

ThemeData _theme(Brightness b) {
  final c = b == Brightness.light ? _light : _dark;
  final scheme = ColorScheme(
    brightness: b,
    primary: c['primary']!,
    onPrimary: c['onPrimary']!,
    primaryContainer: c['primaryContainer']!,
    onPrimaryContainer: c['onPrimaryContainer']!,
    secondary: c['primary']!,
    onSecondary: c['onPrimary']!,
    secondaryContainer: c['primaryContainer']!,
    onSecondaryContainer: c['onPrimaryContainer']!,
    tertiary: c['primary']!,
    onTertiary: c['onPrimary']!,
    tertiaryContainer: c['primaryContainer']!,
    onTertiaryContainer: c['onPrimaryContainer']!,
    error: c['error']!,
    onError: c['onError']!,
    errorContainer: c['errorContainer']!,
    onErrorContainer: c['onErrorContainer']!,
    surface: c['surface']!,
    onSurface: c['onSurface']!,
    onSurfaceVariant: c['onSurfaceVariant']!,
    surfaceContainerLowest: c['surface']!,
    surfaceContainerLow: c['chrome']!,
    surfaceContainer: c['chrome']!,
    surfaceContainerHigh: c['surfaceContainer']!,
    surfaceContainerHighest: c['surfaceContainerHigh']!,
    outline: c['outline']!,
    outlineVariant: c['outlineVariant']!,
    shadow: Colors.black,
    scrim: Colors.black,
    surfaceTint: Colors.transparent,
    inverseSurface: c['onSurface']!,
    onInverseSurface: c['surface']!,
    inversePrimary: c['inversePrimary']!,
  );
  // Parkinsans is a variable font: each style's weight goes on the wght axis
  TextStyle weighted(double size, double line, FontWeight w, [double em = 0]) => TextStyle(
    fontSize: size,
    height: line / size,
    letterSpacing: em * size,
    fontWeight: w,
    fontVariations: [FontVariation('wght', w.value.toDouble())],
  );
  const w4 = FontWeight.w400, w5 = FontWeight.w500, w6 = FontWeight.w600;
  final text = TextTheme(
    displayLarge: weighted(57, 64, w6, -0.02),
    displayMedium: weighted(45, 52, w6, -0.02),
    displaySmall: weighted(36, 44, w6, -0.02),
    headlineLarge: weighted(32, 40, w6, -0.015),
    headlineMedium: weighted(28, 36, w6, -0.015),
    headlineSmall: weighted(24, 32, w6, -0.01),
    titleLarge: weighted(22, 28, w6, -0.01),
    titleMedium: weighted(18, 24, w6),
    titleSmall: weighted(15, 20, w6),
    bodyLarge: weighted(15, 22, w4),
    bodyMedium: weighted(15, 22, w4),
    bodySmall: weighted(13, 18, w4, 0.005),
    labelLarge: weighted(14, 20, w5, 0.005),
    labelMedium: weighted(12, 16, w5, 0.02),
    labelSmall: weighted(11, 16, w5, 0.02),
  );
  final label = text.labelLarge!;
  // Floating things sit one step lighter in dark, where shadows barely show
  final float = b == Brightness.light ? scheme.surface : scheme.surfaceContainerHigh;
  final field = OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none);
  const pill = StadiumBorder();
  const button = Size(64, 40);
  return ThemeData(
    colorScheme: scheme,
    fontFamily: 'Parkinsans',
    textTheme: text,
    extensions: [FramesColors(success: c['success']!, warning: c['warning']!)],
    scaffoldBackgroundColor: scheme.surface,
    iconTheme: IconThemeData(color: scheme.onSurfaceVariant, size: 24),
    appBarTheme: AppBarThemeData(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: text.titleLarge!.copyWith(color: scheme.onSurface),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainer,
      indicatorColor: scheme.primaryContainer,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      height: 72,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => label.copyWith(color: s.contains(WidgetState.selected) ? scheme.onSurface : scheme.onSurfaceVariant),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          size: 24,
          color: s.contains(WidgetState.selected) ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
        ),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    chipTheme: ChipThemeData(
      shape: pill,
      side: BorderSide(color: scheme.outlineVariant),
      selectedColor: scheme.primaryContainer,
      checkmarkColor: scheme.onPrimaryContainer,
      labelStyle: label.copyWith(color: scheme.onSurface),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: float,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shadowColor: Colors.black,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: text.titleLarge!.copyWith(color: scheme.onSurface),
      contentTextStyle: text.bodyMedium!.copyWith(color: scheme.onSurfaceVariant),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: float,
      surfaceTintColor: Colors.transparent,
      elevation: 3,
      shadowColor: Colors.black,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: scheme.outline,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: scheme.inverseSurface,
      actionTextColor: scheme.inversePrimary,
      contentTextStyle: text.bodyMedium!.copyWith(color: scheme.onInverseSurface),
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      minVerticalPadding: 8,
      iconColor: scheme.onSurfaceVariant,
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: scheme.surfaceContainerHigh,
      border: field,
      enabledBorder: field,
      focusedBorder: field.copyWith(borderSide: BorderSide(color: scheme.primary, width: 2)),
      hintStyle: text.bodyLarge!.copyWith(color: scheme.onSurfaceVariant),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: button, shape: pill, textStyle: label),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: button, shape: pill, textStyle: label),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: button, shape: pill, textStyle: label),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: scheme.surfaceContainerHighest,
      circularTrackColor: scheme.surfaceContainerHighest,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: scheme.inverseSurface, borderRadius: BorderRadius.circular(6)),
      textStyle: text.bodySmall!.copyWith(color: scheme.onInverseSurface),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: PredictiveBackPageTransitionsBuilder()},
    ),
  );
}

final framesLight = _theme(Brightness.light);

/// Also the viewer's theme in both modes: it is always black with white controls.
final framesDark = _theme(Brightness.dark);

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
      theme: framesLight,
      darkTheme: framesDark,
      home: AnimatedSwitcher(
        duration: animDur(context, durLong),
        switchInCurve: emphasized,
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
