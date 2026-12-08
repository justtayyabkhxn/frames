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

// Google Photos style tokens (Material 3 baseline), the same values as the web UI
const _light = {
  'surface': Color(0xFFFFFFFF),
  'surfaceContainerLow': Color(0xFFF8FAFD),
  'surfaceContainer': Color(0xFFF0F4F9),
  'surfaceContainerHigh': Color(0xFFE9EEF6),
  'surfaceContainerHighest': Color(0xFFDDE3EA),
  'outlineVariant': Color(0xFFC4C7C5),
  'outline': Color(0xFF747775),
  'onSurface': Color(0xFF1F1F1F),
  'onSurfaceVariant': Color(0xFF444746),
  'primary': Color(0xFF0B57D0),
  'onPrimary': Color(0xFFFFFFFF),
  'primaryContainer': Color(0xFFD3E3FD),
  'onPrimaryContainer': Color(0xFF041E49),
  'pill': Color(0xFFD3E3FD),
  'onPill': Color(0xFF041E49),
  'inverseSurface': Color(0xFF303030),
  'onInverseSurface': Color(0xFFF2F2F2),
  'inversePrimary': Color(0xFFA8C7FA),
  'error': Color(0xFFB3261E),
  'onError': Color(0xFFFFFFFF),
  'errorContainer': Color(0xFFF9DEDC),
  'onErrorContainer': Color(0xFF410E0B),
  'success': Color(0xFF146C2E),
  'warning': Color(0xFF8A5300),
};

const _dark = {
  'surface': Color(0xFF131314),
  'surfaceContainerLow': Color(0xFF1B1B1B),
  'surfaceContainer': Color(0xFF1E1F20),
  'surfaceContainerHigh': Color(0xFF282A2C),
  'surfaceContainerHighest': Color(0xFF333537),
  'outlineVariant': Color(0xFF444746),
  'outline': Color(0xFF8E918F),
  'onSurface': Color(0xFFE3E3E3),
  'onSurfaceVariant': Color(0xFFC4C7C5),
  'primary': Color(0xFFA8C7FA),
  'onPrimary': Color(0xFF062E6F),
  'primaryContainer': Color(0xFF0842A0),
  'onPrimaryContainer': Color(0xFFD3E3FD),
  'pill': Color(0xFF004A77),
  'onPill': Color(0xFFC2E7FF),
  'inverseSurface': Color(0xFFE3E3E3),
  'onInverseSurface': Color(0xFF303030),
  'inversePrimary': Color(0xFF0B57D0),
  'error': Color(0xFFF2B8B5),
  'onError': Color(0xFF601410),
  'errorContainer': Color(0xFF8C1D18),
  'onErrorContainer': Color(0xFFF9DEDC),
  'success': Color(0xFF6DD58C),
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
  // The light-blue pill (navigation, selection, chips) is the secondary container
  final scheme = ColorScheme(
    brightness: b,
    primary: c['primary']!,
    onPrimary: c['onPrimary']!,
    primaryContainer: c['primaryContainer']!,
    onPrimaryContainer: c['onPrimaryContainer']!,
    secondary: c['primary']!,
    onSecondary: c['onPrimary']!,
    secondaryContainer: c['pill']!,
    onSecondaryContainer: c['onPill']!,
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
    surfaceContainerLow: c['surfaceContainerLow']!,
    surfaceContainer: c['surfaceContainer']!,
    surfaceContainerHigh: c['surfaceContainerHigh']!,
    surfaceContainerHighest: c['surfaceContainerHighest']!,
    outline: c['outline']!,
    outlineVariant: c['outlineVariant']!,
    shadow: Colors.black,
    scrim: Colors.black,
    surfaceTint: Colors.transparent,
    inverseSurface: c['inverseSurface']!,
    onInverseSurface: c['onInverseSurface']!,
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
  // Material 3 type scale: regular display, headline and large title; medium titles and labels
  const w4 = FontWeight.w400, w5 = FontWeight.w500, w6 = FontWeight.w600;
  final text = TextTheme(
    displayLarge: weighted(57, 64, w4, -0.005),
    displayMedium: weighted(45, 52, w4),
    displaySmall: weighted(36, 44, w4),
    headlineLarge: weighted(32, 40, w4),
    headlineMedium: weighted(28, 36, w4),
    headlineSmall: weighted(24, 32, w4),
    titleLarge: weighted(22, 28, w4),
    titleMedium: weighted(16, 24, w5, 0.01),
    titleSmall: weighted(14, 20, w5, 0.007),
    bodyLarge: weighted(16, 24, w4, 0.01),
    bodyMedium: weighted(14, 20, w4, 0.01),
    bodySmall: weighted(12, 16, w4, 0.02),
    labelLarge: weighted(14, 20, w5, 0.007),
    labelMedium: weighted(12, 16, w5, 0.03),
    labelSmall: weighted(11, 16, w5, 0.04),
  );
  final label = text.labelLarge!;
  // Raised things (dialogs, menus, sheets) are white in light, one step up from the page in dark
  final float = b == Brightness.light ? scheme.surface : scheme.surfaceContainer;
  final field = OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none);
  const pill = StadiumBorder();
  const button = Size(64, 40);
  WidgetStateProperty<T> bySelected<T>(T selected, T other) =>
      WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? selected : other);
  WidgetStateProperty<T> byFocused<T>(T focused, T other) =>
      WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused) ? focused : other);
  return ThemeData(
    colorScheme: scheme,
    fontFamily: 'Parkinsans',
    textTheme: text,
    extensions: [FramesColors(success: c['success']!, warning: c['warning']!)],
    scaffoldBackgroundColor: scheme.surface,
    canvasColor: scheme.surface,
    iconTheme: IconThemeData(color: scheme.onSurfaceVariant, size: 24),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1, thickness: 1),
    appBarTheme: AppBarThemeData(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: text.titleLarge!.copyWith(color: scheme.onSurface),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surface,
      indicatorColor: scheme.secondaryContainer,
      indicatorShape: pill,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      height: 80,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: bySelected(
        text.labelMedium!.copyWith(
          color: scheme.onSurface,
          fontWeight: w6,
          fontVariations: const [FontVariation('wght', 600)],
        ),
        text.labelMedium!.copyWith(color: scheme.onSurfaceVariant),
      ),
      iconTheme: bySelected(
        IconThemeData(size: 24, color: scheme.onSecondaryContainer),
        IconThemeData(size: 24, color: scheme.onSurfaceVariant),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      side: BorderSide(color: scheme.outlineVariant),
      selectedColor: scheme.secondaryContainer,
      checkmarkColor: scheme.onSecondaryContainer,
      labelStyle: label.copyWith(color: scheme.onSurfaceVariant),
      secondaryLabelStyle: label.copyWith(color: scheme.onSecondaryContainer),
    ),
    // A filled pill that lifts to the raised colour with a shadow while typing
    searchBarTheme: SearchBarThemeData(
      elevation: byFocused<double>(2, 0),
      backgroundColor: byFocused(float, scheme.surfaceContainerHigh),
      shadowColor: const WidgetStatePropertyAll(Colors.black),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      shape: const WidgetStatePropertyAll(pill),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16)),
      textStyle: WidgetStatePropertyAll(text.bodyLarge!.copyWith(color: scheme.onSurface)),
      hintStyle: WidgetStatePropertyAll(text.bodyLarge!.copyWith(color: scheme.onSurfaceVariant)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: float,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shadowColor: Colors.black,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      titleTextStyle: text.headlineSmall!.copyWith(color: scheme.onSurface),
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
      backgroundColor: float,
      modalBackgroundColor: float,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: scheme.outline,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: scheme.inverseSurface,
      actionTextColor: scheme.inversePrimary,
      contentTextStyle: text.bodyMedium!.copyWith(color: scheme.onInverseSurface),
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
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
      decoration: BoxDecoration(color: scheme.inverseSurface, borderRadius: BorderRadius.circular(4)),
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

/// The app's own light or dark theme, for sheets opened from the always-dark viewer.
ThemeData appTheme(BuildContext context) => switch (Settings.theme.value) {
  ThemeMode.light => framesLight,
  ThemeMode.dark => framesDark,
  ThemeMode.system => MediaQuery.platformBrightnessOf(context) == Brightness.dark ? framesDark : framesLight,
};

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
