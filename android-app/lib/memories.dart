import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'motion.dart';
import 'timeline.dart';
import 'viewer.dart';

String memoryTitle(Map m) {
  final year = m['data']?['year'] as int?;
  if (year == null) return 'Memories';
  final n = DateTime.now().year - year;
  return n == 1 ? '1 year ago' : '$n years ago';
}

Route<void> memoryRoute(List memories, int start) => PageRouteBuilder(
  opaque: false,
  transitionDuration: durLong,
  reverseTransitionDuration: durMedium,
  pageBuilder: (_, _, _) => MemoryStory(memories: memories, start: start),
  transitionsBuilder: (_, anim, _, child) => FadeTransition(
    opacity: CurvedAnimation(parent: anim, curve: emphasized, reverseCurve: exitCurve),
    child: child,
  ),
);

/// Full-screen story through "years ago" memories: tap sides to step, hold to pause, swipe down to close.
class MemoryStory extends StatefulWidget {
  const MemoryStory({super.key, required this.memories, this.start = 0});
  final List memories;
  final int start;
  @override
  State<MemoryStory> createState() => _MemoryStoryState();
}

class _MemoryStoryState extends State<MemoryStory> with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this, duration: const Duration(seconds: 5))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _step(1);
    })
    ..forward();
  late var _m = widget.start;
  var _i = 0;
  var _drag = 0.0;

  late final _assets = [
    for (final m in widget.memories) [for (final a in m['assets'] as List) Asset.fromJson(a)],
  ];
  List<Asset> get _photos => _assets[_m];
  Asset get _current => _photos[_i];

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _clock.dispose();
    super.dispose();
  }

  void _step(int d) {
    var m = _m, i = _i + d;
    if (i >= _photos.length) {
      m++;
      i = 0;
    } else if (i < 0) {
      m = m > 0 ? m - 1 : 0;
      i = m == _m ? 0 : _assets[m].length - 1;
    }
    if (m >= _assets.length) return Navigator.pop(context);
    setState(() {
      _m = m;
      _i = i;
    });
    _clock.forward(from: 0);
    final next = i + 1 < _assets[m].length ? _assets[m][i + 1] : (m + 1 < _assets.length ? _assets[m + 1][0] : null);
    if (next != null) {
      precacheImage(NetworkImage(Api.current!.preview(next.id), headers: Api.current!.headers), context);
    }
  }

  Future<void> _open() async {
    _clock.stop();
    await Navigator.of(context).push(viewerRoute(Timeline.fixed(_photos), _current.id));
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    if (mounted) _clock.forward();
  }

  @override
  Widget build(BuildContext context) {
    final api = Api.current!;
    final a = _current;
    final h = MediaQuery.sizeOf(context).height;
    final fade = (_drag.abs() / (h / 3)).clamp(0.0, 1.0);
    final memory = widget.memories[_m] as Map;
    final day = a.date;
    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: 1 - fade),
      body: GestureDetector(
        onTapUp: (d) => _step(d.localPosition.dx < MediaQuery.sizeOf(context).width / 3 ? -1 : 1),
        onLongPressStart: (_) => _clock.stop(),
        onLongPressEnd: (_) => _clock.forward(),
        onVerticalDragStart: (_) => _clock.stop(),
        onVerticalDragUpdate: (d) => setState(() => _drag += d.delta.dy),
        onVerticalDragEnd: (d) {
          if (_drag.abs() > 100 || d.velocity.pixelsPerSecond.dy.abs() > 900) return Navigator.pop(context);
          setState(() => _drag = 0);
          _clock.forward();
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            Transform.translate(
              offset: Offset(0, _drag),
              child: Transform.scale(
                scale: 1 - fade * 0.2,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 350),
                  child: AnimatedBuilder(
                    key: ValueKey(a.id),
                    animation: _clock,
                    // A slow push-in, like a Ken Burns pan
                    builder: (context, child) => Transform.scale(scale: 1 + _clock.value * 0.06, child: child),
                    child: HeroMode(
                      enabled: _i == 0,
                      child: Hero(
                        tag: 'memory-$_m',
                        child: Image.network(
                          api.preview(a.id),
                          headers: api.headers,
                          fit: BoxFit.contain,
                          gaplessPlayback: true,
                          frameBuilder: (context, child, frame, sync) => frame != null || sync
                              ? child
                              : Image.network(api.thumb(a.id), headers: api.headers, fit: BoxFit.contain),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Opacity(
              opacity: 1 - fade,
              child: Column(
                children: [
                  Container(
                    padding: EdgeInsets.fromLTRB(8, MediaQuery.paddingOf(context).top + 8, 8, 16),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black.withValues(alpha: 0.55), Colors.transparent],
                      ),
                    ),
                    child: Column(
                      children: [
                        AnimatedBuilder(
                          animation: _clock,
                          builder: (context, _) => Row(
                            children: [
                              for (var j = 0; j < _photos.length; j++)
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 1.5),
                                    child: LinearProgressIndicator(
                                      value: j < _i ? 1 : (j == _i ? _clock.value : 0),
                                      minHeight: 2.5,
                                      borderRadius: BorderRadius.circular(2),
                                      color: Colors.white,
                                      backgroundColor: Colors.white30,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Row(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.close, color: Colors.white),
                              tooltip: 'Close',
                              onPressed: () => Navigator.pop(context),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    memoryTitle(memory),
                                    style: Theme.of(context).textTheme.titleLarge?.copyWith(color: Colors.white),
                                  ),
                                  Text(
                                    dayTitle(day),
                                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.white70),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.open_in_full, color: Colors.white),
                              tooltip: 'Open photo',
                              onPressed: _open,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
