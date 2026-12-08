import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import 'actions.dart';
import 'api.dart';
import 'info.dart';
import 'main.dart' show framesDark;
import 'motion.dart';
import 'timeline.dart';

/// Opens on `id`; pops with the id of the photo the user ended on (so the grid can scroll to it).
/// Dark tokens in both modes, so its menus, dialogs and the info sheet are dark too.
Route<String> viewerRoute(Timeline t, String id) => PageRouteBuilder<String>(
  opaque: false,
  transitionDuration: durLong,
  reverseTransitionDuration: durMedium,
  pageBuilder: (_, _, _) => Theme(
    data: framesDark,
    child: Viewer(timeline: t, id: id),
  ),
  transitionsBuilder: (_, anim, _, child) =>
      FadeTransition(opacity: CurvedAnimation(parent: anim, curve: emphasized, reverseCurve: exitCurve), child: child),
);

class Viewer extends StatefulWidget {
  const Viewer({super.key, required this.timeline, required this.id});
  final Timeline timeline;
  final String id;
  @override
  State<Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<Viewer> with SingleTickerProviderStateMixin {
  late List<Asset> _items = widget.timeline.loaded;
  late String _id = widget.id;
  String? _fallback;
  late final _pages = PageController(initialPage: _index(_id));
  late final AnimationController _back = AnimationController(vsync: this, duration: const Duration(milliseconds: 200))
    ..addListener(() => setState(() => _drag = _dragFrom * (1 - Curves.easeOut.transform(_back.value))));
  var _chrome = true;
  var _zoomed = false;
  var _fingers = 0;
  var _drag = 0.0;
  var _dragFrom = 0.0;

  /// The photo whose motion (live) video is playing.
  String? _live;
  Timer? _slides;

  int _index(String id) => _items.indexWhere((a) => a.id == id).clamp(0, _items.length - 1);
  Asset get _current => _items[_index(_id)];

  @override
  void initState() {
    super.initState();
    widget.timeline.addListener(_changed);
    widget.timeline.around(_id);
  }

  @override
  void dispose() {
    widget.timeline.removeListener(_changed);
    _slides?.cancel();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _back.dispose();
    _pages.dispose();
    super.dispose();
  }

  /// The list changed (a month arrived, or this photo moved to the Bin): keep showing the right photo.
  void _changed() {
    final items = widget.timeline.loaded;
    if (items.isEmpty) return Navigator.pop(context);
    if (!items.any((a) => a.id == _id)) _id = _fallback ?? items.first.id;
    setState(() => _items = items);
    final i = _index(_id);
    if (_pages.hasClients && _pages.page?.round() != i) _pages.jumpToPage(i);
  }

  void _toggleChrome() {
    if (_slides != null) return _stopSlides();
    _setChrome(!_chrome);
  }

  void _setChrome(bool on) {
    setState(() => _chrome = on);
    SystemChrome.setEnabledSystemUIMode(on ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky);
  }

  /// Full screen, the next photo every few seconds (Settings); a tap stops it.
  void _startSlides() {
    _setChrome(false);
    _slides = Timer.periodic(Duration(seconds: Settings.slideshow.value), (_) {
      if (_index(_id) + 1 >= _items.length) return _stopSlides();
      _pages.nextPage(duration: const Duration(milliseconds: 500), curve: Curves.easeInOut);
    });
  }

  void _stopSlides() {
    _slides?.cancel();
    _slides = null;
    _setChrome(true);
  }

  void _close() {
    // Snap to the photo being shown so a half-swiped neighbour is not part of the way back
    final i = _index(_id);
    if (_pages.hasClients && _pages.page != i.toDouble()) _pages.jumpToPage(i);
    Navigator.pop(context, _id);
  }

  // Swipe down (or up) to close, Google Photos style
  void _dragBy(double dy) {
    if (_slides != null) _stopSlides();
    _back.stop();
    setState(() => _drag += dy);
  }

  void _dragEnd(double vy) {
    if (_drag.abs() > 100 || vy.abs() > 900) return _close();
    _dragFrom = _drag;
    _back.forward(from: 0);
  }

  Future<void> _run(Act act) async {
    final i = _index(_id);
    _fallback = _items.length > 1 ? _items[i + 1 < _items.length ? i + 1 : i - 1].id : null;
    try {
      await act.run(context, widget.timeline, [_current]);
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return const SizedBox.shrink();
    final h = MediaQuery.sizeOf(context).height;
    final progress = (_drag.abs() / (h / 3)).clamp(0.0, 1.0);
    final a = _current;
    final acts = actionsFor(widget.timeline);
    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: 1 - progress),
      body: Listener(
        // Two fingers on the photo are a pinch: the pager must not take them as a swipe
        onPointerDown: (_) => setState(() => _fingers++),
        onPointerUp: (_) => setState(() => _fingers = (_fingers - 1).clamp(0, 10)),
        onPointerCancel: (_) => setState(() => _fingers = (_fingers - 1).clamp(0, 10)),
        child: Stack(
          children: [
            GestureDetector(
              onTap: _toggleChrome,
              child: PageView.builder(
                controller: _pages,
                // Locked while zoomed, pinching or being swiped away, so only one photo is ever in play
                physics: _zoomed || _fingers > 1 || _drag != 0
                    ? const NeverScrollableScrollPhysics()
                    : const PageScrollPhysics(),
                itemCount: _items.length,
                onPageChanged: (i) {
                  setState(() {
                    _id = _items[i].id;
                    _live = null;
                  });
                  if (i < 3 || i > _items.length - 4) widget.timeline.around(_id);
                },
                itemBuilder: (context, i) {
                  final item = _items[i];
                  final current = item.id == _id;
                  final page = item.isVideo
                      ? GestureDetector(
                          onVerticalDragUpdate: (d) => _dragBy(d.delta.dy),
                          onVerticalDragEnd: (d) => _dragEnd(d.velocity.pixelsPerSecond.dy),
                          child: _VideoPage(key: ValueKey(item.id), asset: item, active: current, chrome: _chrome),
                        )
                      : _PhotoPage(
                          key: ValueKey(item.id),
                          asset: item,
                          live: _live == item.id,
                          onLiveEnd: () => setState(() => _live = null),
                          onZoom: (z) => setState(() => _zoomed = z),
                          onDrag: _dragBy,
                          onDragEnd: _dragEnd,
                        );
                  // Only the photo being swiped moves and shrinks, and only it flies back into the grid
                  return HeroMode(
                    enabled: current,
                    child: Transform.translate(
                      offset: Offset(0, current ? _drag : 0),
                      child: Transform.scale(scale: current ? 1 - progress * 0.25 : 1, child: page),
                    ),
                  );
                },
              ),
            ),
            AnimatedOpacity(
              opacity: _chrome && _drag == 0 ? 1 : 0,
              duration: animDur(context, durMedium),
              curve: emphasized,
              child: IgnorePointer(
                ignoring: !_chrome,
                child: Column(
                  children: [
                    _Bar(
                      top: true,
                      shown: _chrome && _drag == 0,
                      children: [
                        IconButton(icon: const Icon(Icons.arrow_back), tooltip: 'Back', onPressed: _close),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                dayTitle(a.date),
                                style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Colors.white),
                              ),
                              Text(
                                '${a.date.hour.toString().padLeft(2, '0')}:${a.date.minute.toString().padLeft(2, '0')}',
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.white70),
                              ),
                            ],
                          ),
                        ),
                        if (a.live != null)
                          IconButton(
                            icon: Icon(
                              _live == a.id ? Icons.motion_photos_pause_outlined : Icons.motion_photos_on_outlined,
                            ),
                            tooltip: 'Play motion photo',
                            onPressed: () => setState(() => _live = _live == a.id ? null : a.id),
                          ),
                        PopupMenuButton<VoidCallback>(
                          icon: const Icon(Icons.more_vert, color: Colors.white),
                          tooltip: 'More',
                          onSelected: (f) => f(),
                          itemBuilder: (_) => [
                            for (final act in acts.skip(3)) _item(act.icon, act.label, () => _run(act)),
                            if (_items.length > 1) _item(Icons.slideshow_outlined, 'Slideshow', _startSlides),
                            if (!widget.timeline.home && widget.timeline.kind != Kind.bin)
                              _item(Icons.photo_outlined, 'Show in Photos', () => revealInPhotos.value = a),
                          ],
                        ),
                      ],
                    ),
                    const Spacer(),
                    _Bar(
                      top: false,
                      shown: _chrome && _drag == 0,
                      children: [
                        for (final act in acts.take(3))
                          _Action(icon: act.iconFor([a]), label: act.label, onTap: () => _run(act)),
                        _Action(
                          icon: Icons.info_outline,
                          label: 'Info',
                          onTap: () => showInfo(context, widget.timeline, a).then((_) {
                            if (mounted) setState(() {});
                          }),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

PopupMenuItem<VoidCallback> _item(IconData icon, String label, VoidCallback f) => PopupMenuItem(
  value: f,
  child: ListTile(leading: Icon(icon), title: Text(label), contentPadding: EdgeInsets.zero),
);

class _Bar extends StatelessWidget {
  const _Bar({required this.top, required this.children, this.shown = true});
  final bool top, shown;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return AnimatedSlide(
      offset: shown ? Offset.zero : Offset(0, top ? -0.35 : 0.35),
      duration: animDur(context, durMedium),
      curve: emphasized,
      child: Container(
        constraints: const BoxConstraints(minHeight: 120),
        alignment: top ? Alignment.topCenter : Alignment.bottomCenter,
        padding: EdgeInsets.only(top: top ? pad.top : 8, bottom: top ? 8 : pad.bottom + 8, left: 4, right: 4),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: top ? Alignment.topCenter : Alignment.bottomCenter,
            end: top ? Alignment.bottomCenter : Alignment.topCenter,
            colors: [Colors.black.withValues(alpha: 0.55), Colors.transparent],
          ),
        ),
        child: IconTheme(
          data: const IconThemeData(color: Colors.white),
          child: DefaultTextStyle(
            style: const TextStyle(color: Colors.white),
            child: Row(
              mainAxisAlignment: top ? MainAxisAlignment.start : MainAxisAlignment.spaceEvenly,
              children: children,
            ),
          ),
        ),
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkResponse(
    onTap: onTap,
    radius: 32,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedSwitcher(
            duration: durShort,
            transitionBuilder: (child, anim) => ScaleTransition(
              scale: CurvedAnimation(parent: anim, curve: Curves.easeOutBack),
              child: child,
            ),
            child: Icon(icon, key: ValueKey(icon)),
          ),
          const SizedBox(height: 4),
          Text(label, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Colors.white)),
        ],
      ),
    ),
  );
}

class _PhotoPage extends StatefulWidget {
  const _PhotoPage({
    super.key,
    required this.asset,
    required this.live,
    required this.onLiveEnd,
    required this.onZoom,
    required this.onDrag,
    required this.onDragEnd,
  });
  final Asset asset;
  final bool live;
  final VoidCallback onLiveEnd;
  final ValueChanged<bool> onZoom;
  final ValueChanged<double> onDrag, onDragEnd;
  @override
  State<_PhotoPage> createState() => _PhotoPageState();
}

class _PhotoPageState extends State<_PhotoPage> with SingleTickerProviderStateMixin {
  final _t = TransformationController();
  late final _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 250));
  Animation<Matrix4>? _tween;
  Offset _tapAt = Offset.zero;
  var _zoomed = false;
  var _pinching = false;

  @override
  void initState() {
    super.initState();
    _anim.addListener(() => _t.value = _tween!.value);
  }

  @override
  void dispose() {
    _anim.dispose();
    _t.dispose();
    super.dispose();
  }

  void _setZoomed(bool z) {
    if (z == _zoomed) return;
    setState(() => _zoomed = z);
    widget.onZoom(z);
  }

  void _doubleTap() {
    final to = _zoomed
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(-_tapAt.dx * 1.5, -_tapAt.dy * 1.5, 0, 1)
            ..scaleByDouble(2.5, 2.5, 1, 1));
    _tween = Matrix4Tween(begin: _t.value, end: to).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOut));
    _anim.forward(from: 0);
    _setZoomed(!_zoomed);
  }

  @override
  Widget build(BuildContext context) {
    final api = Api.current!;
    final a = widget.asset;
    // One gesture handler for pinch, pan and swipe-to-close: a single finger at normal size drags the photo away
    return GestureDetector(
      onDoubleTapDown: (d) => _tapAt = d.localPosition,
      onDoubleTap: _doubleTap,
      child: InteractiveViewer(
        transformationController: _t,
        minScale: 1,
        maxScale: 6,
        panEnabled: _zoomed,
        onInteractionStart: (d) => _pinching = d.pointerCount > 1,
        onInteractionUpdate: (d) {
          if (d.pointerCount > 1) _pinching = true;
          if (!_zoomed && !_pinching) widget.onDrag(d.focalPointDelta.dy);
        },
        onInteractionEnd: (d) {
          if (!_zoomed) widget.onDragEnd(_pinching ? 0 : d.velocity.pixelsPerSecond.dy);
          _pinching = false;
          _setZoomed(_t.value.getMaxScaleOnAxis() > 1.01);
        },
        child: Center(
          child: AspectRatio(
            aspectRatio: a.ratio,
            child: Hero(
              tag: a.id,
              child: widget.live
                  ? _Live(key: ValueKey(a.live), id: a.live!, poster: api.preview(a.id), onEnd: widget.onLiveEnd)
                  : Image.network(
                      api.preview(a.id),
                      headers: api.headers,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      // The grid's thumbnail is already in memory: show it at once, sharpen when the preview lands
                      frameBuilder: (context, child, frame, sync) => frame != null || sync
                          ? child
                          : Image.network(api.thumb(a.id), headers: api.headers, fit: BoxFit.contain),
                      errorBuilder: (_, _, _) =>
                          Image.network(api.thumb(a.id), headers: api.headers, fit: BoxFit.contain),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VideoPage extends StatefulWidget {
  const _VideoPage({super.key, required this.asset, required this.active, required this.chrome});
  final Asset asset;
  final bool active, chrome;
  @override
  State<_VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<_VideoPage> {
  VideoPlayerController? _c;

  @override
  void initState() {
    super.initState();
    if (widget.active) _start();
  }

  @override
  void didUpdateWidget(_VideoPage old) {
    super.didUpdateWidget(old);
    if (widget.active && _c == null) _start();
    if (!widget.active) _c?.pause();
  }

  var _hls = false;
  String? _error;

  /// The original file first; if the phone can't decode it, Frames' HLS stream (converted on the PC by ffmpeg).
  Future<void> _start() async {
    final api = Api.current!;
    final c = _hls
        ? VideoPlayerController.networkUrl(
            Uri.parse('${api.base}/apps/memories/api/video/transcode/android/${widget.asset.fileId}/index.m3u8'),
            httpHeaders: api.headers,
            formatHint: VideoFormat.hls,
          )
        : VideoPlayerController.networkUrl(Uri.parse(api.video(widget.asset.id)), httpHeaders: api.headers);
    _c = c;
    try {
      await c.initialize();
    } catch (_) {
      return _fallback(c);
    }
    if (!mounted) return;
    c.addListener(() {
      if (c.value.hasError) _fallback(c);
    });
    c.setLooping(true);
    if (widget.active) c.play();
    setState(() {});
  }

  Future<void> _fallback(VideoPlayerController failed) async {
    if (_c != failed || !mounted) return;
    _c = null;
    failed.dispose();
    // Only library files have an HLS stream: a Bin item's id is not a file id ('a' marks asset ids)
    if (_hls || !widget.asset.id.startsWith('a')) {
      return setState(() => _error = "This video can't be played on the phone");
    }
    setState(() => _hls = true);
    await _start();
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final api = Api.current!;
    final c = _c;
    final ready = c != null && c.value.isInitialized;
    return Stack(
      alignment: Alignment.center,
      children: [
        Center(
          child: AspectRatio(
            aspectRatio: ready ? c.value.aspectRatio : widget.asset.ratio,
            child: Hero(
              tag: widget.asset.id,
              child: ready
                  ? VideoPlayer(c)
                  : Image.network(api.preview(widget.asset.id), headers: api.headers, fit: BoxFit.contain),
            ),
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _error!,
              style: const TextStyle(color: Colors.white),
              textAlign: TextAlign.center,
            ),
          )
        else if (!ready && widget.active)
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(color: Colors.white),
              if (_hls)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text('Converting on your PC…', style: TextStyle(color: Colors.white70)),
                ),
            ],
          ),
        if (ready && widget.chrome)
          ValueListenableBuilder(
            valueListenable: c,
            builder: (context, v, _) => IconButton(
              iconSize: 40,
              tooltip: v.isPlaying ? 'Pause' : 'Play',
              style: IconButton.styleFrom(
                backgroundColor: Colors.black.withValues(alpha: 0.55),
                foregroundColor: Colors.white,
              ),
              icon: Icon(v.isPlaying ? Icons.pause : Icons.play_arrow),
              onPressed: () => v.isPlaying ? c.pause() : c.play(),
            ),
          ),
        if (ready && widget.chrome)
          Positioned(
            left: 16,
            right: 16,
            bottom: MediaQuery.paddingOf(context).bottom + 84,
            child: VideoProgressIndicator(c, allowScrubbing: true, padding: const EdgeInsets.symmetric(vertical: 12)),
          ),
      ],
    );
  }
}

/// The video half of a motion photo, played once in place of the still.
class _Live extends StatefulWidget {
  const _Live({super.key, required this.id, required this.poster, required this.onEnd});
  final String id, poster;
  final VoidCallback onEnd;
  @override
  State<_Live> createState() => _LiveState();
}

class _LiveState extends State<_Live> {
  late final _c = VideoPlayerController.networkUrl(
    Uri.parse(Api.current!.video(widget.id)),
    httpHeaders: Api.current!.headers,
  );
  var _ended = false;

  @override
  void initState() {
    super.initState();
    _c.addListener(_tick);
    _c.initialize().then((_) => mounted ? _c.play() : null, onError: (_) => _end());
  }

  void _tick() {
    final v = _c.value;
    if (v.hasError || (v.isInitialized && v.duration > Duration.zero && v.position >= v.duration)) _end();
    if (mounted) setState(() {});
  }

  void _end() {
    if (_ended || !mounted) return;
    _ended = true;
    widget.onEnd();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _c.value.isInitialized
      ? VideoPlayer(_c)
      : Image.network(widget.poster, headers: Api.current!.headers, fit: BoxFit.contain);
}
