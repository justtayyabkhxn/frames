import 'package:flutter/material.dart';

import 'actions.dart';
import 'api.dart';
import 'cleanup.dart';
import 'motion.dart';
import 'timeline.dart';
import 'viewer.dart';

const _monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];
const _monthDays = [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];

/// Month-day as the server counts it: March 15 is 315.
int monthDayOf(DateTime d) => d.month * 100 + d.day;
String monthDayLabel(int md) => '${md % 100} ${_monthNames[md ~/ 100 - 1]}';

enum _Mark { keep, bin, favorite }

typedef _Card = ({Map item, int year});

/// "This day in past years": one photo at a time, swipe left to bin, right to keep.
class RewindPage extends StatefulWidget {
  const RewindPage({super.key, required this.monthDay});
  final int monthDay;
  @override
  State<RewindPage> createState() => _RewindPageState();
}

class _RewindPageState extends State<RewindPage> {
  List<_Card>? _deck;
  var _done = 0;
  final _marks = <String, _Mark>{};
  final _history = <String>[];
  var _busy = false;
  Api get api => Api.current!;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final years = ((await api.get('/cleanup/rewind/${widget.monthDay}')) as Map)['years'] as List;
      final lists = await Future.wait([
        for (final y in years) api.get('/cleanup/rewind/${widget.monthDay}/${y['year']}'),
      ]);
      final deck = <_Card>[];
      for (final (i, l) in lists.indexed) {
        for (final a in (l as Map)['assets'] as List) {
          if (a['kept'] == true) {
            _done++;
          } else {
            deck.add((item: a as Map, year: years[i]['year'] as int));
          }
        }
      }
      if (mounted) setState(() => _deck = deck);
    } catch (e) {
      if (mounted) {
        setState(() => _deck = []);
        snack(context, '$e');
      }
    }
  }

  int get _left => (_deck?.length ?? 0) - _history.length;
  _Card? get _top => _left > 0 ? _deck![_history.length] : null;

  void _mark(_Mark m) {
    final c = _top;
    if (c == null) return;
    setState(() {
      _marks[c.item['id']] = m;
      _history.add(c.item['id']);
    });
  }

  void _undo() => setState(() => _marks.remove(_history.removeLast()));

  List<String> _ids(_Mark m) => [
    for (final e in _marks.entries)
      if (e.value == m) e.key,
  ];

  /// Sends the choices; the day counts as reviewed once every photo has been seen.
  Future<bool> _save() async {
    setState(() => _busy = true);
    try {
      final trash = _ids(_Mark.bin), fav = _ids(_Mark.favorite), keep = _ids(_Mark.keep);
      const max = 1000;
      final calls = [
        trash.length,
        fav.length,
        keep.length,
      ].map((n) => (n / max).ceil()).fold(1, (a, b) => a > b ? a : b);
      List<String> part(List<String> l, int i) => l.skip(i * max).take(max).toList();
      for (var i = 0; i < calls; i++) {
        await api.post('/cleanup/commit', {
          'queue': 'rewind',
          'trashIds': part(trash, i),
          'favoriteIds': part(fav, i),
          'keepIds': part(keep, i),
          if (_left == 0 && i == calls - 1) 'completeMonthDay': widget.monthDay,
        });
      }
      if (trash.isNotEmpty) Timeline.photos?.refresh();
      if (mounted && trash.isNotEmpty) snack(context, '${trash.length} moved to the Bin');
      _marks.clear();
      return true;
    } catch (e) {
      if (mounted) snack(context, '$e');
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Unsaved marks are saved or discarded first; false when the user stays on this day.
  Future<bool> _settle() async {
    if (_marks.isEmpty) return true;
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save your choices?'),
        content: Text('${_ids(_Mark.bin).length} photos are marked for the Bin.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Discard')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
        ],
      ),
    );
    if (save == null || !mounted) return false;
    return !save || await _save();
  }

  Future<void> _leave() async {
    if (await _settle() && mounted) Navigator.pop(context);
  }

  Future<void> _otherDay() async {
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime(2024, widget.monthDay ~/ 100, widget.monthDay % 100),
      firstDate: DateTime(2024),
      lastDate: DateTime(2024, 12, 31),
      helpText: 'Pick a day (any year)',
    );
    if (d == null || !mounted || !await _settle() || !mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => RewindPage(monthDay: monthDayOf(d))));
  }

  @override
  Widget build(BuildContext context) {
    final deck = _deck;
    final c = _top;
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: _marks.isEmpty,
      onPopInvokedWithResult: (didPop, _) => didPop ? null : _leave(),
      child: Scaffold(
        appBar: AppBar(
          title: Text(monthDayLabel(widget.monthDay)),
          actions: [
            IconButton(icon: const Icon(Icons.undo), tooltip: 'Undo', onPressed: _history.isEmpty ? null : _undo),
            IconButton(icon: const Icon(Icons.event_outlined), tooltip: 'Another day', onPressed: _otherDay),
          ],
        ),
        body: deck == null
            ? const Center(child: CircularProgressIndicator())
            : c == null
            ? _summary(deck.isEmpty)
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      '${c.year} · ${DateTime.now().year - c.year} years ago · $_left left',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                  Expanded(
                    child: Dismissible(
                      key: ValueKey(c.item['id']),
                      background: _hint(Icons.check_circle_outline, 'Keep', Alignment.centerLeft, scheme.primary),
                      secondaryBackground: _hint(Icons.delete_outline, 'Bin', Alignment.centerRight, scheme.error),
                      onDismissed: (d) => _mark(d == DismissDirection.startToEnd ? _Mark.keep : _Mark.bin),
                      child: GestureDetector(
                        onTap: () =>
                            Navigator.of(context)
                                .push(viewerRoute(Timeline.fixed([cleanupAsset(c.item)]), c.item['id'])),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(20),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                ColoredBox(color: scheme.surfaceContainerHighest),
                                Image.network(api.preview(c.item['id']), headers: api.headers, fit: BoxFit.contain),
                                if (c.item['type'] == 'VIDEO')
                                  const Center(child: Icon(Icons.play_circle_outline, size: 64, color: Colors.white)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.paddingOf(context).bottom + 16),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton.filledTonal(
                          iconSize: 32,
                          icon: const Icon(Icons.delete_outline),
                          tooltip: 'Bin',
                          onPressed: () => _mark(_Mark.bin),
                        ),
                        IconButton.filledTonal(
                          iconSize: 32,
                          icon: const Icon(Icons.favorite_border),
                          tooltip: 'Favourite',
                          onPressed: () => _mark(_Mark.favorite),
                        ),
                        IconButton.filled(
                          iconSize: 32,
                          icon: const Icon(Icons.check),
                          tooltip: 'Keep',
                          onPressed: () => _mark(_Mark.keep),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _hint(IconData icon, String label, Alignment at, Color color) => Container(
    alignment: at,
    padding: const EdgeInsets.symmetric(horizontal: 32),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 48, color: color),
        Text(label, style: TextStyle(color: color)),
      ],
    ),
  );

  Widget _summary(bool empty) {
    final bin = _ids(_Mark.bin).length, fav = _ids(_Mark.favorite).length;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.history, size: 64, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            Text(
              empty
                  ? (_done > 0 ? 'You already went through this day' : 'No photos from this day in past years')
                  : 'All done',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (!empty) ...[
              const SizedBox(height: 8),
              Text('$bin to the Bin · $fav new favourites · ${_history.length - bin - fav} kept'),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _busy
                    ? null
                    : () async {
                        if (await _save() && mounted) Navigator.pop(context);
                      },
                child: const Text('Done'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Every day of the year, shaded by how many photos were taken on it; reviewed days are ticked.
class CleanupCalendarPage extends StatefulWidget {
  const CleanupCalendarPage({super.key});
  @override
  State<CleanupCalendarPage> createState() => _CleanupCalendarPageState();
}

class _CleanupCalendarPageState extends State<CleanupCalendarPage> {
  late Future<Map> _data = _load();
  final _now = DateTime.now();

  Future<Map> _load() async => await Api.current!.get('/cleanup/calendar') as Map;

  Future<void> _open(int md) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => RewindPage(monthDay: md)));
    if (!mounted) return;
    setState(() {
      _data = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Cleanup calendar')),
      body: FadeFutureBuilder(
        future: _data,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final d = snap.data!;
          final days = {for (final x in d['days'] as List) x['monthDay'] as int: x as Map};
          final most = days.values.fold<int>(1, (m, x) => (x['assetCount'] as int) > m ? x['assetCount'] : m);
          final today = monthDayOf(_now);
          return ListView(
            controller: ScrollController(initialScrollOffset: (_now.month - 1) * 300.0),
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                '${d['daysReviewed']} days reviewed · ${d['streak']}-day streak',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              for (var m = 1; m <= 12; m++) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
                  child: Text(_monthNames[m - 1], style: Theme.of(context).textTheme.titleMedium),
                ),
                GridView.count(
                  crossAxisCount: 7,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 4,
                  children: [
                    for (var day = 1; day <= _monthDays[m - 1]; day++)
                      _cell(m * 100 + day, days[m * 100 + day], most, today, scheme),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _cell(int md, Map? d, int most, int today, ColorScheme scheme) {
    final n = (d?['assetCount'] as int?) ?? 0;
    final reviewed = d?['reviewedAt'] != null && n > 0;
    final shade = n == 0 ? 0.0 : 0.15 + 0.85 * (n / most).clamp(0, 1);
    // Density runs from primary-container to primary; reviewed days are ticked on a neutral cell
    final bg = reviewed || n == 0
        ? scheme.surfaceContainerHigh
        : Color.lerp(scheme.primaryContainer, scheme.primary, shade)!;
    final fg = reviewed || n == 0
        ? scheme.onSurfaceVariant
        : (shade > 0.5 ? scheme.onPrimary : scheme.onPrimaryContainer);
    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: md == today ? BorderSide(color: scheme.primary, width: 2) : BorderSide.none,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: n == 0 ? null : () => _open(md),
        child: Center(
          child: reviewed
              ? Icon(Icons.check, size: 18, color: fg)
              : Text('${md % 100}', style: TextStyle(color: fg, fontSize: 13)),
        ),
      ),
    );
  }
}
