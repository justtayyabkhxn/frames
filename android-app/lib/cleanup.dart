import 'package:flutter/material.dart';

import 'actions.dart';
import 'api.dart';
import 'cleanup_locations.dart';
import 'cleanup_rewind.dart';
import 'collections.dart';
import 'motion.dart';
import 'settings.dart';
import 'timeline.dart';
import 'viewer.dart';

/// Frames' cleanup queues (same as the web app's Utilities): what can go, and how much space it frees.
const _queues = [
  (
    id: 'duplicates',
    title: 'Duplicates',
    icon: Icons.content_copy_outlined,
    groups: true,
    about: 'Near-identical photos. Keep the best, bin the rest.',
  ),
  (id: 'bursts', title: 'Bursts', icon: Icons.burst_mode_outlined, groups: true, about: 'Photos taken seconds apart.'),
  (
    id: 'space_hogs',
    title: 'Large files',
    icon: Icons.sd_storage_outlined,
    groups: false,
    about: 'Videos and photos over 100 MB.',
  ),
  (
    id: 'screenshots',
    title: 'Screenshots',
    icon: Icons.screenshot_outlined,
    groups: false,
    about: 'Screenshots and screen captures.',
  ),
];

class CleanupPage extends StatefulWidget {
  const CleanupPage({super.key});
  @override
  State<CleanupPage> createState() => _CleanupPageState();
}

class _CleanupPageState extends State<CleanupPage> {
  late Future<List> _counts = _load();

  static Future<List> _load() {
    final api = Api.current!;
    return Future.wait([
      for (final q in _queues) api.get('/cleanup/queues/${q.id}/count').catchError((_) => {'count': 0, 'bytes': 0}),
      api.get('/cleanup/trash').catchError((_) => {'count': 0, 'bytes': 0}),
    ]);
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (!mounted) return;
    setState(() {
      _counts = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Free up space')),
      body: FadeFutureBuilder(
        future: _counts,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final c = snap.data!;
          final total = c.take(_queues.length).fold<num>(0, (s, x) => s + ((x['bytes'] as num?) ?? 0));
          return RefreshIndicator(
            onRefresh: () async => setState(() {
              _counts = _load();
            }),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  color: scheme.primaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          formatBytes(total),
                          style: Theme.of(context).textTheme.headlineMedium
                              ?.copyWith(color: scheme.onPrimaryContainer, fontVariations: semibold),
                        ),
                        Text('could be freed on your PC', style: TextStyle(color: scheme.onPrimaryContainer)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                for (final (i, q) in _queues.indexed)
                  ListTile(
                    leading: CircleAvatar(
                      backgroundColor: scheme.surfaceContainerHigh,
                      child: Icon(q.icon, color: scheme.onSurfaceVariant),
                    ),
                    title: Text(q.title),
                    subtitle: Text(
                      '${c[i]['count']} ${q.groups ? 'groups' : 'items'} · ${formatBytes(c[i]['bytes'] ?? 0)}\n${q.about}',
                    ),
                    isThreeLine: true,
                    trailing: const Icon(Icons.chevron_right),
                    enabled: (c[i]['count'] ?? 0) > 0,
                    onTap: () => _open(q.groups ? _GroupReview(q.id, q.title) : _ListReview(q.id, q.title)),
                  ),
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: scheme.surfaceContainerHigh,
                    child: Icon(Icons.history, color: scheme.onSurfaceVariant),
                  ),
                  title: const Text('Rewind'),
                  subtitle: const Text('This day in past years: keep or bin, one photo at a time'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _open(RewindPage(monthDay: monthDayOf(DateTime.now()))),
                ),
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: scheme.surfaceContainerHigh,
                    child: Icon(Icons.calendar_month_outlined, color: scheme.onSurfaceVariant),
                  ),
                  title: const Text('Cleanup calendar'),
                  subtitle: const Text('Every day of the year; pick one to rewind'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _open(const CleanupCalendarPage()),
                ),
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: scheme.surfaceContainerHigh,
                    child: Icon(Icons.add_location_alt_outlined, color: scheme.onSurfaceVariant),
                  ),
                  title: const Text('Add locations'),
                  subtitle: const Text('Days with photos that have no place'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _open(const AddLocationsPage()),
                ),
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: scheme.surfaceContainerHigh,
                    child: Icon(Icons.delete_outline, color: scheme.onSurfaceVariant),
                  ),
                  title: const Text('Bin'),
                  subtitle: Text('${c.last['count']} items · ${formatBytes(c.last['bytes'] ?? 0)}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => openBin(context),
                ),
                if ((c[0]['count'] ?? 0) == 0)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'Duplicates are found by the AI engine on your PC, after it has looked at your photos.',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A cleanup queue item as an [Asset], for the viewer.
Asset cleanupAsset(Map j) => Asset(
  id: j['id'],
  ratio: (j['width'] ?? 1) / ((j['height'] ?? 1) == 0 ? 1 : (j['height'] ?? 1)),
  date: DateTime.parse(j['localDateTime']),
  isVideo: j['type'] == 'VIDEO',
  duration: (j['duration'] as num?)?.toInt(),
  favorite: j['isFavorite'] == true,
);

Future<void> _commit(String queue, {List<String> trash = const [], List<String> keep = const []}) async {
  await Api.current!.post('/cleanup/commit', {'queue': queue, 'trashIds': trash, 'keepIds': keep});
  if (trash.isNotEmpty) Timeline.photos?.refresh();
}

/// Groups of look-alikes: tap photos to choose which to keep; the others go to the Bin.
class _GroupReview extends StatefulWidget {
  const _GroupReview(this.queue, this.title);
  final String queue, title;
  @override
  State<_GroupReview> createState() => _GroupReviewState();
}

class _GroupReviewState extends State<_GroupReview> {
  List<Map>? _groups;
  Object? _error;
  final _keep = <String, Set<String>>{};
  var _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Api.current!.get('/cleanup/queues/${widget.queue}?limit=100') as Map;
      if (!mounted) return;
      setState(() {
        _groups = (res['groups'] as List).cast<Map>();
        for (final g in _groups!) {
          _keep[g['groupId']] = {g['suggestedKeepId'] as String};
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// Groups come a page at a time: once every one shown is handled, the next page loads.
  Future<void> _handled(Iterable<Map> done) async {
    if (!mounted) return;
    setState(() {
      _groups!.removeWhere(done.contains);
      if (_groups!.isEmpty) _groups = null;
    });
    if (_groups == null) await _load();
  }

  Future<void> _resolve(List<Map> groups) async {
    setState(() => _busy = true);
    try {
      final keep = [for (final g in groups) ..._keep[g['groupId']]!];
      final trash = [
        for (final g in groups)
          for (final a in g['assets'])
            if (!_keep[g['groupId']]!.contains(a['id'])) a['id'] as String,
      ];
      if (widget.queue == 'duplicates') {
        // Like the web's duplicates review: the kept copy also takes over albums and favourites
        final res = await Api.current!.post('/duplicates/resolve', {
          'groups': [
            for (final g in groups)
              {
                'duplicateId': g['groupId'],
                'keepAssetIds': _keep[g['groupId']]!.toList(),
                'trashAssetIds': [
                  for (final a in g['assets'])
                    if (!_keep[g['groupId']]!.contains(a['id'])) a['id'],
                ],
              },
          ],
        }) as List;
        if (trash.isNotEmpty) Timeline.photos?.refresh();
        final failed = res.where((r) => r['success'] != true).length;
        if (failed > 0) throw ApiError('$failed groups could not be resolved');
      } else {
        await _commit(widget.queue, trash: trash, keep: keep);
      }
      if (mounted) snack(context, '${trash.length} moved to the Bin');
      await _handled(groups);
    } catch (e) {
      if (mounted) snack(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Not look-alikes after all: the group stops being suggested.
  Future<void> _dismiss(Map g) async {
    try {
      await Api.current!.delete('/duplicates/${g['groupId']}', {});
      await _handled([g]);
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups;
    final scheme = Theme.of(context).colorScheme;
    final api = Api.current!;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      bottomNavigationBar: groups == null || groups.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton.icon(
                  onPressed: _busy ? null : () => _resolve(List.of(groups)),
                  icon: const Icon(Icons.auto_fix_high),
                  label: Text('Keep the best of all ${groups.length} groups'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                ),
              ),
            ),
      body: groups == null
          ? Center(child: _error == null ? const CircularProgressIndicator() : Text('$_error'))
          : groups.isEmpty
          ? const Center(child: Text('All clear'))
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 16),
              itemCount: groups.length,
              itemBuilder: (context, i) {
                final g = groups[i];
                final keep = _keep[g['groupId']]!;
                final assets = (g['assets'] as List).cast<Map>();
                return Card(
                  margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${assets.length} photos · ${dayTitle(DateTime.parse(assets.first['localDateTime']))}',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 120,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: assets.length,
                            separatorBuilder: (_, _) => const SizedBox(width: 8),
                            itemBuilder: (context, k) {
                              final a = assets[k];
                              final kept = keep.contains(a['id']);
                              return GestureDetector(
                                onTap: () => setState(() {
                                  if (!kept) {
                                    keep.add(a['id']);
                                  } else if (keep.length > 1) {
                                    keep.remove(a['id']);
                                  }
                                }),
                                onLongPress: () => Navigator.of(
                                  context,
                                ).push(viewerRoute(Timeline.fixed([for (final x in assets) cleanupAsset(x)]), a['id'])),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  width: 110,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: kept ? scheme.primary : Colors.transparent, width: 3),
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(9),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        Opacity(
                                          opacity: kept ? 1 : 0.55,
                                          child: Image.network(
                                            api.thumb(a['id']),
                                            headers: api.headers,
                                            fit: BoxFit.cover,
                                          ),
                                        ),
                                        Positioned(
                                          left: 4,
                                          right: 4,
                                          bottom: 4,
                                          child: Row(
                                            children: [
                                              Icon(
                                                kept ? Icons.check_circle : Icons.delete_outline,
                                                size: 18,
                                                color: Colors.white,
                                                shadows: const [Shadow(blurRadius: 4)],
                                              ),
                                              const Spacer(),
                                              Text(
                                                formatBytes(a['fileSize'] ?? 0),
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 11,
                                                  shadows: [Shadow(blurRadius: 4)],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (widget.queue == 'duplicates')
                              TextButton(
                                onPressed: _busy ? null : () => _dismiss(g),
                                child: const Text('Not duplicates'),
                              ),
                            TextButton(
                              onPressed: _busy ? null : () => _resolve([g]),
                              child: Text(
                                keep.length == assets.length ? 'Keep all' : 'Bin ${assets.length - keep.length}',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// A flat list (large files, screenshots): select what to bin, or mark the rest as keepers.
class _ListReview extends StatefulWidget {
  const _ListReview(this.queue, this.title);
  final String queue, title;
  @override
  State<_ListReview> createState() => _ListReviewState();
}

class _ListReviewState extends State<_ListReview> {
  List<Map>? _items;
  Object? _error;
  final _picked = <String>{};
  var _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Api.current!.get('/cleanup/queues/${widget.queue}?limit=300') as Map;
      if (mounted) setState(() => _items = (res['items'] as List).cast<Map>());
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _apply(bool bin) async {
    setState(() => _busy = true);
    try {
      final ids = _picked.toList();
      await _commit(widget.queue, trash: bin ? ids : const [], keep: bin ? const [] : ids);
      if (!mounted) return;
      setState(() {
        _items!.removeWhere((a) => _picked.contains(a['id']));
        _picked.clear();
        // Items come a page at a time: once every one shown is handled, the next page loads
        if (_items!.isEmpty) _items = null;
      });
      snack(context, bin ? '${ids.length} moved to the Bin' : '${ids.length} kept');
      if (_items == null) await _load();
    } catch (e) {
      if (mounted) snack(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final api = Api.current!;
    final scheme = Theme.of(context).colorScheme;
    final size = items?.where((a) => _picked.contains(a['id'])).fold<num>(0, (s, a) => s + (a['fileSize'] ?? 0)) ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: Text(_picked.isEmpty ? widget.title : '${_picked.length} selected · ${formatBytes(size)}'),
        actions: [
          if (items != null && items.isNotEmpty)
            TextButton(
              onPressed: () => setState(
                () => _picked.length == items.length
                    ? _picked.clear()
                    : _picked.addAll(items.map((a) => a['id'] as String)),
              ),
              child: Text(_picked.length == items.length ? 'Select none' : 'Select all'),
            ),
        ],
      ),
      bottomNavigationBar: _picked.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(onPressed: _busy ? null : () => _apply(false), child: const Text('Keep')),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Theme.of(context).colorScheme.error,
                          foregroundColor: Theme.of(context).colorScheme.onError,
                        ),
                        onPressed: _busy ? null : () => _apply(true),
                        child: const Text('Move to Bin'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
      body: items == null
          ? Center(child: _error == null ? const CircularProgressIndicator() : Text('$_error'))
          : items.isEmpty
          ? const Center(child: Text('All clear'))
          : GridView.builder(
              padding: const EdgeInsets.all(2),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 130,
                mainAxisSpacing: 2,
                crossAxisSpacing: 2,
              ),
              itemCount: items.length,
              itemBuilder: (context, i) {
                final a = items[i];
                final on = _picked.contains(a['id']);
                return GestureDetector(
                  onTap: () => setState(() => on ? _picked.remove(a['id']) : _picked.add(a['id'])),
                  onLongPress: () =>
                      Navigator.of(context)
                          .push(viewerRoute(Timeline.fixed([for (final x in items) cleanupAsset(x)]), a['id'])),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AnimatedPadding(
                        duration: const Duration(milliseconds: 150),
                        padding: EdgeInsets.all(on ? 10 : 0),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(on ? 10 : 0),
                          child: Image.network(api.thumb(a['id']), headers: api.headers, fit: BoxFit.cover),
                        ),
                      ),
                      Positioned(
                        right: 6,
                        bottom: 6,
                        child: Text(
                          formatBytes(a['fileSize'] ?? 0),
                          style: const TextStyle(color: Colors.white, fontSize: 11, shadows: [Shadow(blurRadius: 4)]),
                        ),
                      ),
                      Positioned(
                        left: 6,
                        top: 6,
                        child: Icon(
                          on ? Icons.check_circle : Icons.radio_button_unchecked,
                          color: on ? scheme.primary : Colors.white,
                          shadows: const [Shadow(blurRadius: 4)],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
