import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'actions.dart';
import 'api.dart';
import 'motion.dart';
import 'viewer.dart';

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String monthTitle(DateTime d) => '${_months[d.month - 1]} ${d.year}';
String dayTitle(DateTime d) {
  final now = DateTime.now();
  final today = DateTime.utc(now.year, now.month, now.day);
  final day = DateTime.utc(d.year, d.month, d.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  final short = '${_days[d.weekday - 1]}, ${d.day} ${_months[d.month - 1].substring(0, 3)}';
  return d.year == now.year ? short : '$short ${d.year}';
}

/// "Show in Photos": the home screen switches to the Photos tab and scrolls to this photo's day.
final revealInPhotos = ValueNotifier<Asset?>(null);

class Bucket {
  Bucket(this.month, this.count, [this.assets]);
  final DateTime month;
  final int count;
  List<Asset>? assets;
  bool loading = false;
}

/// A date-ordered set of photos (the whole library, an album, a person...), loaded a month at a time.
class Timeline extends ChangeNotifier {
  Timeline(this.query, {this.kind = Kind.library, this.home = false});

  /// A fixed list (search results, a memory): already loaded, grouped by month.
  Timeline.fixed(List<Asset> assets, {this.kind = Kind.library}) : query = null, home = false {
    for (final a in assets) {
      final m = DateTime.utc(a.date.year, a.date.month);
      if (buckets.isEmpty || buckets.last.month != m) buckets.add(Bucket(m, 0, []));
      buckets.last.assets!.add(a);
    }
    ready = true;
  }

  final String? query;
  final Kind kind;

  /// The Photos tab itself.
  final bool home;

  /// The Photos tab's timeline: it keeps the months it loaded, so changes made elsewhere reload it.
  static Timeline? photos;
  final buckets = <Bucket>[];

  /// A photo the grid should scroll to once its month is laid out.
  Asset? target;

  void reveal(Asset a) {
    target = a;
    notifyListeners();
  }

  bool ready = false;
  String? error;

  Future<void> init() async {
    if (query == null) return;
    try {
      final list = await Api.current!.get('/timeline/buckets?$query') as List;
      buckets
        ..clear()
        ..addAll(list.map((b) => Bucket(DateTime.parse(b['timeBucket']), b['count'])));
      error = null;
    } catch (e) {
      error = '$e';
    }
    ready = true;
    notifyListeners();
  }

  /// Reloads for changes made elsewhere: loaded months stay loaded (refetched when their count changed),
  /// so the grid keeps its place and an open viewer its photo.
  Future<void> refresh() async {
    try {
      final list = await Api.current!.get('/timeline/buckets?$query') as List;
      final old = {for (final b in buckets) b.month: b.assets};
      final next = [for (final j in list) Bucket(DateTime.parse(j['timeBucket']), j['count'])];
      for (final b in next) {
        final had = old[b.month];
        if (had != null) b.assets = had.length == b.count ? had : await _month(b.month);
      }
      buckets
        ..clear()
        ..addAll(next);
      error = null;
      notifyListeners();
    } catch (_) {}
  }

  Future<List<Asset>> _month(DateTime m) async => Asset.fromColumns(
    await Api.current!.get('/timeline/bucket?$query&timeBucket=${m.year}-${m.month.toString().padLeft(2, '0')}-01'),
  );

  Future<void> load(int i) async {
    if (i < 0 || i >= buckets.length) return;
    final b = buckets[i];
    if (b.assets != null || b.loading || query == null) return;
    b.loading = true;
    try {
      b.assets = await _month(b.month);
      notifyListeners();
    } catch (_) {
      // Retried when the month scrolls into view again
    } finally {
      b.loading = false;
    }
  }

  List<Asset> get loaded => [for (final b in buckets) ...?b.assets];

  /// Photos here, loaded or not.
  int get total => buckets.fold(0, (n, b) => n + (b.assets?.length ?? b.count));

  /// The viewer is near this photo: make sure the neighbouring months are there to swipe into.
  void around(String id) {
    final i = buckets.indexWhere((b) => b.assets?.any((a) => a.id == id) ?? false);
    if (i < 0) return;
    load(i - 1);
    load(i + 1);
  }

  void touch() => notifyListeners();

  String? param(String key) => query == null ? null : Uri.splitQueryString(query!)[key];

  void remove(Set<String> ids) {
    for (final b in buckets) {
      b.assets?.removeWhere((a) => ids.contains(a.id));
    }
    notifyListeners();
  }
}

/// One line of the grid: a date header, or a row of up to `cols` photos (placeholders until loaded).
class _Row {
  _Row.header(this.title, this.bucket, this.extent) : assets = null, count = 0;
  _Row.photos(this.assets, this.bucket, this.extent) : title = null, count = assets!.length;
  _Row.empty(this.count, this.bucket, this.extent) : title = null, assets = null;
  final String? title;
  final List<Asset>? assets;
  final int count;
  final int bucket;
  final double extent;
}

/// Pinch levels, Google Photos style: comfortable days, then compact months. Columns follow the screen width.
const _levels = [(size: 124.0, byDay: true), (size: 76.0, byDay: false), (size: 50.0, byDay: false)];
int _colsFor(double width, int level) => max(3 + level * 2, (width / _levels[level].size).round());
const _gap = 2.0;

class TimelineView extends StatefulWidget {
  const TimelineView({super.key, required this.timeline, this.title, this.header, this.actions = const []});
  final Timeline timeline;
  final Widget? title;
  final Widget? header;
  final List<Widget> actions;

  @override
  State<TimelineView> createState() => _TimelineViewState();
}

class _TimelineViewState extends State<TimelineView> with SingleTickerProviderStateMixin {
  // Pinching between levels: the new grid settles in from slightly bigger or smaller
  late final _zoomAnim = AnimationController(vsync: this, duration: const Duration(milliseconds: 280), value: 1);
  var _zoomFrom = 1.0;
  final _scroll = ScrollController();
  final _selected = <String>{};
  var _level = 0;
  var _rows = <_Row>[];
  var _offsets = <double>[];
  var _width = 0.0;
  var _cols = 3;
  final _pointers = <int, Offset>{};
  double? _pinchStart;
  var _pinched = false;
  var _scrubbing = false;
  var _showScrubber = false;
  Timer? _hide;
  final _headerKey = GlobalKey();
  var _headerH = 0.0;

  Timeline get t => widget.timeline;

  @override
  void initState() {
    super.initState();
    t.addListener(_changed);
    if (!t.ready) t.init();
    _scroll.addListener(_scrolled);
  }

  @override
  void dispose() {
    _zoomAnim.dispose();
    t.removeListener(_changed);
    _scroll.dispose();
    _hide?.cancel();
    super.dispose();
  }

  void _changed() => setState(() => _rows = []);

  void _scrolled() {
    if (_scrubbing) return;
    if (!_showScrubber && _scroll.position.maxScrollExtent > 4000) setState(() => _showScrubber = true);
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _showScrubber = false);
    });
  }

  void _build(double width) {
    final level = _levels[_level];
    final cols = _colsFor(width, _level);
    _cols = cols;
    final cell = (width - _gap * (cols - 1)) / cols;
    final rowH = cell + _gap;
    final headH = level.byDay ? 52.0 : 60.0;
    final rows = <_Row>[];
    void chunk(List<Asset> list, int b) {
      for (var i = 0; i < list.length; i += cols) {
        rows.add(_Row.photos(list.sublist(i, min(i + cols, list.length)), b, rowH));
      }
    }

    for (final (i, b) in t.buckets.indexed) {
      final assets = b.assets;
      if (assets == null) {
        rows.add(_Row.header(monthTitle(b.month), i, headH));
        for (var n = b.count; n > 0; n -= cols) {
          rows.add(_Row.empty(min(n, cols), i, rowH));
        }
      } else if (!level.byDay) {
        rows.add(_Row.header(monthTitle(b.month), i, headH));
        chunk(assets, i);
      } else {
        var start = 0;
        for (var k = 1; k <= assets.length; k++) {
          final split =
              k == assets.length ||
              assets[k].date.day != assets[start].date.day ||
              assets[k].date.month != assets[start].date.month;
          if (!split) continue;
          rows.add(_Row.header(dayTitle(assets[start].date), i, headH));
          chunk(assets.sublist(start, k), i);
          start = k;
        }
      }
    }
    _rows = rows;
    _width = width;
    var o = 0.0;
    _offsets = [for (final r in rows) (o += r.extent) - r.extent];
  }

  double get _top => _headerH + kToolbarHeight + MediaQuery.paddingOf(context).top;

  /// The header (memories) is measured after layout: sizes can't be read while building.
  void _measure(Duration _) {
    final h = _headerKey.currentContext?.size?.height ?? 0;
    if (mounted && h != _headerH) setState(() => _headerH = h);
  }

  int _rowAt(double offset) {
    var lo = 0, hi = _offsets.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_offsets[mid] <= offset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return max(0, lo);
  }

  /// Change the zoom level, keeping the photo at the top of the screen in place.
  void _zoom(int delta) {
    final next = (_level + delta).clamp(0, _levels.length - 1);
    if (next == _level || _rows.isEmpty) return;
    final row = _rows[_rowAt(max(0, _scroll.offset - _top))];
    final anchor = row.assets?.first.id;
    final bucket = row.bucket;
    _zoomFrom = delta < 0 ? 0.9 : 1.1;
    _zoomAnim.forward(from: 0);
    setState(() {
      _level = next;
      _build(_width);
    });
    var i = _rows.indexWhere(
      (r) => anchor != null ? r.assets?.any((a) => a.id == anchor) ?? false : r.bucket == bucket,
    );
    if (i < 0) i = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients && _scroll.offset > 0) {
        _scroll.jumpTo(min(_offsets[i] + _top, _scroll.position.maxScrollExtent));
      }
    });
  }

  void _pointer(PointerEvent e) {
    if (e is PointerDownEvent || e is PointerMoveEvent) _pointers[e.pointer] = e.position;
    if (e is PointerUpEvent || e is PointerCancelEvent) _pointers.remove(e.pointer);
    if (_pointers.length != 2) {
      _pinchStart = null;
      _pinched = false;
      return;
    }
    final [a, b] = _pointers.values.toList();
    final d = (a - b).distance;
    _pinchStart ??= d;
    if (_pinched) return;
    final ratio = d / _pinchStart!;
    if (ratio > 1.25 || ratio < 0.8) {
      _pinched = true;
      _zoom(ratio > 1 ? -1 : 1);
    }
  }

  Future<void> _open(Asset a) async {
    final id = await Navigator.of(context).push<String>(viewerRoute(t, a.id));
    if (id == null || !mounted || !_scroll.hasClients) return;
    // Back from the viewer on another photo: bring it into view so it lands in its spot
    final i = _rows.indexWhere((r) => r.assets?.any((x) => x.id == id) ?? false);
    if (i < 0) return;
    final y = _offsets[i] + _top;
    final view = _scroll.position.viewportDimension;
    if (y < _scroll.offset + kToolbarHeight || y > _scroll.offset + view - 120) {
      _scroll.jumpTo((y - view / 3).clamp(0, _scroll.position.maxScrollExtent));
    }
  }

  /// Scrolls to `t.target`, or to its day if it isn't here (archived); waits for its month if that isn't loaded.
  void _reveal(Duration _) {
    final a = t.target;
    if (a == null || !mounted || !_scroll.hasClients || _rows.isEmpty) return;
    final b = t.buckets.indexWhere((b) => b.month.year == a.date.year && b.month.month == a.date.month);
    final loaded = b >= 0 && t.buckets[b].assets != null;
    var i = _rows.indexWhere((r) => r.assets?.any((x) => x.id == a.id) ?? false);
    if (i < 0 && loaded) {
      i = _rows.indexWhere((r) => r.bucket == b && (r.assets?.any((x) => !x.date.isAfter(a.date)) ?? false));
    }
    if (i < 0) i = _rows.indexWhere((r) => r.bucket == b);
    if (i < 0 || loaded) t.target = null;
    if (!loaded) t.load(b);
    if (i < 0) return;
    final view = _scroll.position.viewportDimension;
    _scroll.jumpTo((_offsets[i] + _top - view / 3).clamp(0, _scroll.position.maxScrollExtent));
  }

  void _tap(Asset a) {
    if (_selected.isEmpty) {
      _open(a);
    } else {
      HapticFeedback.selectionClick();
      setState(() => _selected.contains(a.id) ? _selected.remove(a.id) : _selected.add(a.id));
    }
  }

  // Long-press, then slide across photos to select them all (Google Photos style)
  var _dragBase = <String>{};
  var _dragOrder = <String, int>{};
  var _dragAnchor = 0;
  var _dragLast = -1;

  void _dragStart(Asset a) {
    HapticFeedback.mediumImpact();
    final all = t.loaded;
    _dragOrder = {for (final (i, x) in all.indexed) x.id: i};
    _dragAnchor = _dragLast = _dragOrder[a.id] ?? 0;
    setState(() {
      _selected.add(a.id);
      _dragBase = {..._selected};
    });
  }

  void _dragTo(Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || _rows.isEmpty) return;
    final local = box.globalToLocal(global);
    final y = _scroll.offset + local.dy - _top;
    if (y < 0) return;
    final r = _rows[_rowAt(y)];
    final col = (local.dx / (_width / _cols)).floor();
    if (r.assets == null || col < 0 || col >= r.assets!.length) return;
    final i = _dragOrder[r.assets![col].id];
    if (i == null || i == _dragLast) return;
    _dragLast = i;
    HapticFeedback.selectionClick();
    final all = t.loaded;
    final (lo, hi) = i < _dragAnchor ? (i, _dragAnchor) : (_dragAnchor, i);
    setState(() {
      _selected
        ..clear()
        ..addAll(_dragBase)
        ..addAll([for (var k = lo; k <= hi && k < all.length; k++) all[k].id]);
    });
  }

  Future<void> _run(Act act) async {
    final picked = t.loaded.where((a) => _selected.contains(a.id)).toList();
    try {
      await act.run(context, t, picked);
      if (mounted) setState(_selected.clear);
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
  }

  List<Widget> _selectionActions() {
    final acts = actionsFor(t);
    final picked = t.loaded.where((a) => _selected.contains(a.id)).toList();
    return [
      for (final act in acts.take(3))
        IconButton(icon: Icon(act.iconFor(picked)), tooltip: act.label, onPressed: () => _run(act)),
      if (acts.length > 3)
        PopupMenuButton<Act>(
          onSelected: _run,
          itemBuilder: (_) => [
            for (final act in acts.skip(3))
              PopupMenuItem(
                value: act,
                child: ListTile(leading: Icon(act.icon), title: Text(act.label), contentPadding: EdgeInsets.zero),
              ),
          ],
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    WidgetsBinding.instance.addPostFrameCallback(_measure);
    if (t.target != null) WidgetsBinding.instance.addPostFrameCallback(_reveal);
    return LayoutBuilder(
      builder: (context, box) {
        if (_rows.isEmpty || _width != box.maxWidth) _build(box.maxWidth);
        final selecting = _selected.isNotEmpty;
        return Listener(
          onPointerDown: _pointer,
          onPointerMove: _pointer,
          onPointerUp: _pointer,
          onPointerCancel: _pointer,
          child: Stack(
            children: [
              AnimatedBuilder(
                animation: _zoomAnim,
                builder: (context, child) {
                  final v = Curves.easeOutCubic.transform(_zoomAnim.value);
                  return Opacity(
                    opacity: 0.35 + 0.65 * v,
                    child: Transform.scale(scale: _zoomFrom + (1 - _zoomFrom) * v, child: child),
                  );
                },
                child: RefreshIndicator(
                  edgeOffset: kToolbarHeight + MediaQuery.paddingOf(context).top,
                  onRefresh: () async {
                    if (t.query == null) return;
                    await t.init();
                  },
                  child: CustomScrollView(
                    controller: _scroll,
                    physics: _pointers.length > 1 ? const NeverScrollableScrollPhysics() : null,
                    slivers: [
                      SliverAppBar(
                        floating: true,
                        snap: true,
                        pinned: selecting,
                        backgroundColor: scheme.surface.withValues(alpha: 0.94),
                        surfaceTintColor: Colors.transparent,
                        leading: selecting
                            ? IconButton(icon: const Icon(Icons.close), onPressed: () => setState(_selected.clear))
                            : null,
                        automaticallyImplyLeading: !selecting,
                        title: AnimatedSwitcher(
                          duration: durShort,
                          switchInCurve: emphasized,
                          transitionBuilder: (child, anim) => FadeTransition(
                            opacity: anim,
                            child: SlideTransition(
                              position: Tween(begin: const Offset(0, 0.3), end: Offset.zero).animate(anim),
                              child: child,
                            ),
                          ),
                          child: selecting
                              ? Text('${_selected.length} selected', key: const ValueKey('selecting'))
                              : KeyedSubtree(key: const ValueKey('title'), child: widget.title ?? const SizedBox()),
                        ),
                        actions: selecting ? _selectionActions() : widget.actions,
                      ),
                      SliverToBoxAdapter(
                        child: KeyedSubtree(key: _headerKey, child: widget.header ?? const SizedBox.shrink()),
                      ),
                      if (!t.ready)
                        const SliverFillRemaining(child: Center(child: CircularProgressIndicator()))
                      else if (t.error != null)
                        SliverFillRemaining(
                          child: _Message(icon: Icons.cloud_off, text: t.error!),
                        )
                      else if (_rows.isEmpty)
                        const SliverFillRemaining(
                          child: _Message(icon: Icons.photo_outlined, text: 'No photos here yet'),
                        )
                      else
                        SliverVariedExtentList(
                          itemExtentBuilder: (i, _) => i < _rows.length ? _rows[i].extent : null,
                          delegate: SliverChildBuilderDelegate(childCount: _rows.length, (context, i) {
                            final r = _rows[i];
                            if (r.assets == null) {
                              t.load(r.bucket);
                              t.load(r.bucket + 1);
                            }
                            return r.title != null ? _header(r) : _photoRow(r, scheme);
                          }),
                        ),
                      SliverToBoxAdapter(child: SizedBox(height: 96 + MediaQuery.paddingOf(context).bottom)),
                    ],
                  ),
                ),
              ),
              if (_rows.isNotEmpty) _scrubber(scheme),
            ],
          ),
        );
      },
    );
  }

  Widget _header(_Row r) {
    final big = !_levels[_level].byDay;
    final assets = _selected.isEmpty
        ? const <Asset>[]
        : [for (final x in _rows.skip(_rows.indexOf(r) + 1).takeWhile((x) => x.title == null)) ...?x.assets];
    final all = assets.isNotEmpty && assets.every((a) => _selected.contains(a.id));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              r.title!,
              style: big
                  ? Theme.of(context).textTheme.titleLarge
                  : Theme.of(context).textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w600, fontVariations: semibold),
            ),
          ),
          if (_selected.isNotEmpty && assets.isNotEmpty)
            IconButton(
              icon: Icon(all ? Icons.check_circle : Icons.radio_button_unchecked),
              onPressed: () => setState(
                () => all ? _selected.removeAll(assets.map((a) => a.id)) : _selected.addAll(assets.map((a) => a.id)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _photoRow(_Row r, ColorScheme scheme) {
    final cols = _cols;
    final cell = r.extent - _gap;
    return Padding(
      padding: const EdgeInsets.only(bottom: _gap),
      child: Row(
        children: [
          for (var k = 0; k < cols; k++) ...[
            if (k > 0) const SizedBox(width: _gap),
            SizedBox(
              width: cell,
              height: cell,
              child: k >= r.count
                  ? null
                  : r.assets == null
                  ? ColoredBox(color: scheme.surfaceContainerHighest)
                  : Thumb(
                      asset: r.assets![k],
                      selected: _selected.contains(r.assets![k].id),
                      selecting: _selected.isNotEmpty,
                      small: cols > 3,
                      onTap: () => _tap(r.assets![k]),
                      onLongPressStart: (_) => _dragStart(r.assets![k]),
                      onLongPressMove: (d) => _dragTo(d.globalPosition),
                    ),
            ),
          ],
        ],
      ),
    );
  }

  /// Fast scroller on the right edge: appears while scrolling, drag it to jump through the years.
  Widget _scrubber(ColorScheme scheme) {
    if (!_scroll.hasClients || !_scroll.position.hasContentDimensions) {
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? setState(() {}) : null);
      return const SizedBox.shrink();
    }
    final pos = _scroll.position;
    return Positioned.fill(
      top: MediaQuery.paddingOf(context).top + kToolbarHeight,
      bottom: MediaQuery.paddingOf(context).bottom + 80,
      child: LayoutBuilder(
        builder: (context, box) {
          const thumbH = 48.0;
          final track = box.maxHeight - thumbH;
          return AnimatedBuilder(
            animation: _scroll,
            builder: (context, _) {
              final frac = pos.maxScrollExtent > 0 ? (_scroll.offset / pos.maxScrollExtent).clamp(0.0, 1.0) : 0.0;
              final row = _rows[_rowAt(max(0, _scroll.offset - _top))];
              final month = t.buckets[row.bucket].month;
              void drag(double dy) {
                _scroll.jumpTo(((dy - thumbH / 2) / track).clamp(0.0, 1.0) * pos.maxScrollExtent);
              }

              return AnimatedOpacity(
                opacity: _showScrubber || _scrubbing ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: IgnorePointer(
                  ignoring: !_showScrubber && !_scrubbing,
                  child: Stack(
                    children: [
                      if (_scrubbing)
                        Positioned(
                          right: 64,
                          top: frac * track + 6,
                          child: Material(
                            color: scheme.primaryContainer,
                            borderRadius: BorderRadius.circular(18),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              child: Text(
                                monthTitle(month),
                                style: TextStyle(
                                  color: scheme.onPrimaryContainer,
                                  fontWeight: FontWeight.w600,
                                  fontVariations: semibold,
                                ),
                              ),
                            ),
                          ),
                        ),
                      Positioned(
                        right: 0,
                        top: frac * track,
                        child: GestureDetector(
                          onVerticalDragStart: (d) => setState(() => _scrubbing = true),
                          onVerticalDragUpdate: (d) {
                            final box = context.findRenderObject() as RenderBox;
                            drag(box.globalToLocal(d.globalPosition).dy);
                          },
                          onVerticalDragEnd: (_) {
                            setState(() => _scrubbing = false);
                            _scrolled();
                          },
                          child: Container(
                            width: 52,
                            height: thumbH,
                            alignment: Alignment.centerRight,
                            child: Container(
                              width: 34,
                              height: thumbH,
                              decoration: BoxDecoration(
                                color: scheme.secondaryContainer,
                                borderRadius: const BorderRadius.horizontal(left: Radius.circular(24)),
                                boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black26)],
                              ),
                              child: Icon(Icons.unfold_more, size: 20, color: scheme.onSecondaryContainer),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class Thumb extends StatelessWidget {
  const Thumb({
    super.key,
    required this.asset,
    this.selected = false,
    this.selecting = false,
    this.small = false,
    this.onTap,
    this.onLongPressStart,
    this.onLongPressMove,
  });
  final Asset asset;
  final bool selected, selecting, small;
  final VoidCallback? onTap;
  final GestureLongPressStartCallback? onLongPressStart;
  final GestureLongPressMoveUpdateCallback? onLongPressMove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final api = Api.current!;
    return RepaintBoundary(
      child: GestureDetector(
        onTap: onTap,
        onLongPressStart: onLongPressStart,
        onLongPressMoveUpdate: onLongPressMove,
        child: AnimatedContainer(
          duration: durShort,
          curve: emphasized,
          color: selected ? scheme.primaryContainer : scheme.surfaceContainerHighest,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedPadding(
                duration: durShort,
                curve: emphasized,
                padding: EdgeInsets.all(selected ? 12 : 0),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: selected ? 10 : 0),
                  duration: durShort,
                  curve: emphasized,
                  builder: (context, r, child) => ClipRRect(borderRadius: BorderRadius.circular(r), child: child),
                  child: Hero(
                    tag: asset.id,
                    child: Image.network(
                      api.thumb(asset.id),
                      headers: api.headers,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      frameBuilder: (context, child, frame, sync) => sync
                          ? child
                          : AnimatedOpacity(
                              opacity: frame == null ? 0 : 1,
                              duration: durMedium,
                              curve: emphasized,
                              child: child,
                            ),
                      errorBuilder: (_, _, _) => Icon(Icons.broken_image_outlined, color: scheme.outline),
                    ),
                  ),
                ),
              ),
              if (asset.isVideo && !small)
                Positioned(
                  top: 6,
                  right: 6,
                  child: Row(
                    children: [
                      Text(
                        formatDuration(asset.duration ?? 0),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          fontVariations: semibold,
                          shadows: [Shadow(blurRadius: 4)],
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(
                        Icons.play_circle_fill,
                        size: 16,
                        color: Colors.white,
                        shadows: [Shadow(blurRadius: 4)],
                      ),
                    ],
                  ),
                ),
              if (!small)
                Positioned(
                  left: 6,
                  bottom: 6,
                  child: AnimatedScale(
                    scale: asset.favorite ? 1 : 0,
                    duration: durShort,
                    curve: Curves.easeOutBack,
                    child: const Icon(Icons.star, size: 16, color: Colors.white, shadows: [Shadow(blurRadius: 4)]),
                  ),
                ),
              Positioned(
                left: 6,
                top: 6,
                child: AnimatedScale(
                  scale: selecting ? 1 : 0,
                  duration: durShort,
                  curve: emphasized,
                  child: AnimatedSwitcher(
                    duration: durShort,
                    transitionBuilder: (child, anim) => ScaleTransition(scale: anim, child: child),
                    child: Icon(
                      selected ? Icons.check_circle : Icons.radio_button_unchecked,
                      key: ValueKey(selected),
                      size: 22,
                      color: selected ? scheme.primary : Colors.white,
                      shadows: const [Shadow(blurRadius: 4)],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}
