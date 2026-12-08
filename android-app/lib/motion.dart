import 'package:flutter/material.dart';

/// Frames motion tokens, the same values as the web UI.
const emphasized = Cubic(0.2, 0, 0, 1);
const exitCurve = Cubic(0.3, 0, 0.8, 0.15);
const durInstant = Duration(milliseconds: 90);
const durShort = Duration(milliseconds: 160);
const durMedium = Duration(milliseconds: 240);
const durLong = Duration(milliseconds: 400);

bool _reduced(BuildContext? context) =>
    (context == null ? null : MediaQuery.maybeDisableAnimationsOf(context)) ??
    WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;

/// `d`, or no animation when the system asks for reduced motion.
Duration animDur(BuildContext context, Duration d) => _reduced(context) ? Duration.zero : d;

/// A network image that fades in once decoded; cached images show at once.
class NetImage extends StatelessWidget {
  const NetImage(this.url, {super.key, required this.headers, this.fit = BoxFit.cover, this.error});
  final String url;
  final Map<String, String> headers;
  final BoxFit fit;
  final Widget? error;
  @override
  Widget build(BuildContext context) => Image.network(
    url,
    headers: headers,
    fit: fit,
    gaplessPlayback: true,
    frameBuilder: (context, child, frame, sync) => sync
        ? child
        : AnimatedOpacity(opacity: frame == null ? 0 : 1, duration: durMedium, curve: emphasized, child: child),
    errorBuilder: error == null ? null : (_, _, _) => error!,
  );
}

/// Marks when a list first appeared: its items stagger in only then, not when scrolled back into view.
class EntranceScope extends StatefulWidget {
  const EntranceScope({super.key, required this.child});
  final Widget child;
  @override
  State<EntranceScope> createState() => _EntranceScopeState();
}

class _EntranceScopeState extends State<EntranceScope> {
  final _start = DateTime.now();
  @override
  Widget build(BuildContext context) => _Since(start: _start, child: widget.child);
}

class _Since extends InheritedWidget {
  const _Since({required this.start, required super.child});
  final DateTime start;
  @override
  bool updateShouldNotify(_Since old) => false;
}

/// Fades and lifts a list item in when its list first appears, a little later for each index (capped).
class Entrance extends StatefulWidget {
  const Entrance({super.key, required this.index, required this.child, this.offset = 0.06});
  final int index;
  final double offset;
  final Widget child;
  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: durLong);
  late final _curve = CurvedAnimation(parent: _c, curve: emphasized);

  @override
  void initState() {
    super.initState();
    final start = context.getInheritedWidgetOfExactType<_Since>()?.start;
    final fresh = start != null && DateTime.now().difference(start) < const Duration(milliseconds: 600);
    if (!fresh || widget.index > 14 || _reduced(null)) {
      _c.value = 1;
    } else {
      Future.delayed(Duration(milliseconds: 35 * widget.index), () => mounted ? _c.forward() : null);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _curve,
    child: SlideTransition(
      position: Tween(begin: Offset(0, widget.offset), end: Offset.zero).animate(_curve),
      child: widget.child,
    ),
  );
}

/// Cross-fades between loading, error and content (keyed by which one is shown).
class FadeSwitch extends StatelessWidget {
  const FadeSwitch({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: durMedium,
    switchInCurve: emphasized,
    switchOutCurve: exitCurve,
    layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
    child: child,
  );
}

/// A FutureBuilder whose spinner fades into the content (drop-in: same builder).
class FadeFutureBuilder<T> extends StatelessWidget {
  const FadeFutureBuilder({super.key, required this.future, required this.builder});
  final Future<T>? future;
  final AsyncWidgetBuilder<T> builder;
  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: future,
    builder: (context, snap) => FadeSwitch(
      child: KeyedSubtree(
        key: ValueKey((snap.hasData, snap.hasError, snap.connectionState == ConnectionState.done)),
        child: EntranceScope(child: builder(context, snap)),
      ),
    ),
  );
}
