import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import 'actions.dart';
import 'api.dart';
import 'collections.dart';
import 'edit.dart';
import 'main.dart' show appTheme;
import 'motion.dart';
import 'people.dart';
import 'timeline.dart';

/// Details sheet: rating, description, date, file, camera, place, tags, albums and faces. Most of it is editable.
/// It follows the app's light or dark theme, though the viewer under it is always dark.
Future<void> showInfo(BuildContext context, Timeline t, Asset a) {
  final theme = appTheme(context);
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: theme.bottomSheetTheme.modalBackgroundColor,
    builder: (_) => Theme(
      data: theme,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.95,
        builder: (_, scroll) => _Info(timeline: t, asset: a, scroll: scroll),
      ),
    ),
  );
}

class _Info extends StatefulWidget {
  const _Info({required this.timeline, required this.asset, required this.scroll});
  final Timeline timeline;
  final Asset asset;
  final ScrollController scroll;
  @override
  State<_Info> createState() => _InfoState();
}

class _InfoState extends State<_Info> {
  Map<String, dynamic>? _j;
  List _albums = const [], _faces = const [];
  var _ratings = true;
  Object? _error;

  Api get api => Api.current!;
  Asset get a => widget.asset;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([
        api.get('/assets/${a.id}'),
        api.get('/albums?assetId=${a.id}'),
        api.get('/faces?id=${a.id}').catchError((_) => []),
        api.get('/users/me/preferences').catchError((_) => {}),
      ]);
      if (!mounted) return;
      setState(() {
        _j = r[0];
        _albums = r[1];
        _faces = r[2];
        _ratings = r[3]?['ratings']?['enabled'] != false;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// Runs an edit, then shows the photo as the PC now has it.
  Future<void> _edit(Future<Object?> Function() fn) async {
    try {
      await fn();
      await _load();
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) => FadeSwitch(
    child: KeyedSubtree(key: ValueKey(_j != null || _error != null), child: _content(context)),
  );

  Widget _content(BuildContext context) {
    if (_error != null) return SizedBox(height: 200, child: Center(child: Text('$_error')));
    final j = _j;
    if (j == null) return const SizedBox(height: 200, child: Center(child: CircularProgressIndicator()));
    final x = (j['exifInfo'] ?? {}) as Map<String, dynamic>;
    final d = DateTime.parse(j['localDateTime']);
    final mb = ((x['fileSizeInByte'] ?? 0) as num) / 1024 / 1024;
    final camera = [x['make'], x['model']].whereType<String>().join(' ');
    final settings = [
      if (x['fNumber'] != null) 'ƒ/${x['fNumber']}',
      if (x['exposureTime'] != null) '${x['exposureTime']}s',
      if (x['focalLength'] != null) '${x['focalLength']}mm',
      if (x['iso'] != null) 'ISO ${x['iso']}',
    ].join('  ·  ');
    final place = [x['city'], x['state'], x['country']].whereType<String>().join(', ');
    final lat = (x['latitude'] as num?)?.toDouble(), lon = (x['longitude'] as num?)?.toDouble();
    final at = lat != null && lon != null ? LatLng(lat, lon) : null;
    final description = '${x['description'] ?? ''}';
    final rating = (x['rating'] as num?)?.toInt() ?? 0;
    final tags = (j['tags'] as List? ?? const []);
    final scheme = Theme.of(context).colorScheme;
    final faint = TextStyle(color: scheme.onSurfaceVariant);

    return ListView(
      controller: widget.scroll,
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text('Details', style: Theme.of(context).textTheme.titleLarge),
        ),
        if (_ratings)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                for (var i = 1; i <= 5; i++)
                  IconButton(
                    icon: AnimatedScale(
                      scale: i <= rating ? 1.15 : 1,
                      duration: durShort,
                      curve: Curves.easeOutBack,
                      child: AnimatedSwitcher(
                        duration: durShort,
                        transitionBuilder: (child, anim) => ScaleTransition(scale: anim, child: child),
                        child: Icon(
                          i <= rating ? Icons.star : Icons.star_border,
                          key: ValueKey(i <= rating),
                          color: i <= rating ? scheme.primary : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    tooltip: i == 1 ? '1 star' : '$i stars',
                    onPressed: () {
                      final next = i == rating ? 0 : i;
                      HapticFeedback.selectionClick();
                      setState(() => x['rating'] = next);
                      _edit(() => api.put('/assets/${a.id}', {'rating': next}));
                    },
                  ),
              ],
            ),
          ),
        ListTile(
          leading: const Icon(Icons.notes),
          title: Text(
            description.isEmpty ? 'Add a description' : description,
            style: description.isEmpty ? faint : null,
          ),
          onTap: () => _edit(() => editDescription(context, [a], description)),
        ),
        ListTile(
          leading: const Icon(Icons.calendar_today_outlined),
          title: Text(d.year == DateTime.now().year ? '${dayTitle(d)}, ${d.year}' : dayTitle(d)),
          subtitle: Text(
            '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}'
            '${x['timeZone'] != null ? '  ${x['timeZone']}' : ''}',
          ),
          trailing: const Icon(Icons.edit_outlined),
          onTap: () => _edit(() async {
            if (await editDates(context, [a], timeZone: x['timeZone'])) widget.timeline.touch();
            return null;
          }),
        ),
        ListTile(
          leading: const Icon(Icons.image_outlined),
          title: Text(j['originalFileName'] ?? ''),
          subtitle: Text.rich(
            TextSpan(
              text: '${j['width']} × ${j['height']}  ·  ${mb.toStringAsFixed(1)} MB\n',
              children: [
                TextSpan(
                  text: '${j['originalPath']}',
                  style: const TextStyle(fontFamily: 'monospace'),
                ),
              ],
            ),
          ),
          isThreeLine: true,
        ),
        if (camera.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.camera_outlined),
            title: Text(camera),
            subtitle: Text([settings, x['lensModel']].whereType<String>().where((s) => s.isNotEmpty).join('\n')),
          ),
        ListTile(
          leading: const Icon(Icons.place_outlined),
          title: Text(
            place.isNotEmpty
                ? place
                : at != null
                ? '${lat!.toStringAsFixed(5)}, ${lon!.toStringAsFixed(5)}'
                : 'Add a location',
            style: at == null ? faint : null,
          ),
          trailing: const Icon(Icons.edit_location_alt_outlined),
          onTap: () => _edit(() => editLocations(context, [a], at: at)),
        ),
        _Heading('Tags'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final t in tags)
                InputChip(
                  label: Text('${t['value']}'),
                  onPressed: () => openCollection(context, '${t['name']}', 'tagId=${t['id']}&order=desc'),
                  onDeleted: () => _edit(
                    () => api.delete('/tags/${t['id']}/assets', {
                      'ids': [a.id],
                    }),
                  ),
                ),
              ActionChip(
                avatar: const Icon(Icons.add),
                label: const Text('Add tag'),
                onPressed: () => _edit(() => addTags(context, [a], have: {for (final t in tags) '${t['value']}'})),
              ),
            ],
          ),
        ),
        if (_faces.isNotEmpty) ...[
          _Heading('People'),
          SizedBox(
            height: 104,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [for (final f in _faces) _face(f)],
            ),
          ),
        ],
        if (_albums.isNotEmpty) ...[
          _Heading('In albums'),
          for (final al in _albums)
            ListTile(
              leading: const Icon(Icons.photo_album_outlined),
              title: Text('${al['albumName']}'),
              subtitle: Text('${al['assetCount']} items'),
              onTap: () => openAlbum(context, al),
            ),
        ],
      ],
    );
  }

  Widget _face(Map f) {
    final p = f['person'] as Map?;
    final name = '${p?['name'] ?? ''}';
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => p == null ? _faceMenu(f) : openPerson(context, p),
      onLongPress: () => _faceMenu(f),
      child: SizedBox(
        width: 80,
        child: Column(
          children: [
            const SizedBox(height: 4),
            CircleAvatar(
              radius: 30,
              backgroundImage: NetworkImage('${api.base}/api/faces/${f['id']}/thumbnail', headers: api.headers),
            ),
            const SizedBox(height: 6),
            Text(
              p == null ? 'Who is this?' : (name.isEmpty ? 'Add a name' : name),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _faceMenu(Map f) async {
    final assigned = f['person'] != null;
    final v = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.swap_horiz),
              title: Text(assigned ? 'Move to another person' : 'Choose a person'),
              onTap: () => Navigator.pop(context, 'move'),
            ),
            ListTile(
              leading: const Icon(Icons.person_add_alt),
              title: const Text('New person'),
              onTap: () => Navigator.pop(context, 'new'),
            ),
            if (assigned)
              ListTile(
                leading: const Icon(Icons.person_remove_outlined),
                title: const Text('Not a person here (remove)'),
                onTap: () => Navigator.pop(context, 'remove'),
              ),
          ],
        ),
      ),
    );
    if (v == null || !mounted) return;
    await _edit(() async {
      if (v == 'remove') return api.delete('/faces/${f['id']}', {});
      String? into;
      if (v == 'move') {
        into = (await pickPerson(context, 'Who is this?', exclude: f['person']?['id']))?['id'];
      } else {
        final name = await askText(context, 'New person', 'Name');
        if (name == null) return null;
        into = (await api.post('/people', {'name': name}))['id'];
      }
      if (into != null) await api.put('/faces/${f['id']}', {'id': into});
      return null;
    });
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
}
