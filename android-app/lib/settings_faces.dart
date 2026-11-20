import 'package:flutter/material.dart';

import 'actions.dart';
import 'api.dart';
import 'motion.dart';
import 'people.dart';

const _repair = '/admin/face-repair';

Widget _faceAvatar(String? faceId, double r) {
  final api = Api.current!;
  return CircleAvatar(
    radius: r,
    backgroundImage: faceId == null
        ? null
        : NetworkImage('${api.base}/api$_repair/faces/$faceId/thumbnail', headers: api.headers),
    child: faceId == null ? const Icon(Icons.person_outline) : null,
  );
}

String _named(String? name) => name?.isNotEmpty == true ? name! : 'Unnamed person';

/// Face cleanup: a scan finds faces filed under the wrong person; review them person by person.
class FaceCleanupPage extends StatefulWidget {
  const FaceCleanupPage({super.key});
  @override
  State<FaceCleanupPage> createState() => _FaceCleanupPageState();
}

class _FaceCleanupPageState extends State<FaceCleanupPage> {
  late Future<Map?> _scan = _load();
  var _scanning = false;
  Api get api => Api.current!;

  Future<Map?> _load() async => await api.get('$_repair/scan/latest') as Map?;
  void _reload() => setState(() {
    _scan = _load();
  });

  Future<void> _run() async {
    setState(() => _scanning = true);
    try {
      await api.post('$_repair/scan', {'params': {}});
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
    if (!mounted) return;
    setState(() => _scanning = false);
    _reload();
  }

  Future<void> _dismiss(Map p) async {
    await api.post('$_repair/decline', {
      'persons': [
        {
          'personId': p['personId'],
          'suspectedOwnerIds': [for (final o in p['suspectedOwners']) o['ownerPersonId']],
        },
      ],
    });
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Face cleanup'),
        actions: [
          IconButton(
            icon: const Icon(Icons.history),
            tooltip: 'Decisions',
            onPressed: () =>
                Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const _Resolutions()))
                    .then((_) => _reload()),
          ),
        ],
      ),
      body: FadeFutureBuilder(
        future: _scan,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final s = snap.data;
          final persons = (s?['persons'] as List?) ?? const [];
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                ListTile(
                  leading: const Icon(Icons.face_retouching_natural),
                  title: Text(
                    s == null
                        ? 'No scan yet'
                        : s['status'] == 'failed'
                        ? 'The last scan failed'
                        : persons.isEmpty
                        ? 'Nothing to review'
                        : '${persons.length} people to review',
                  ),
                  subtitle: Text(
                    s?['error'] ??
                        'Finds faces that look like someone other than the person they are filed under. '
                            'Needs the AI engine on the PC.',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: FilledButton.tonalIcon(
                    icon: _scanning
                        ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.search),
                    label: Text(_scanning ? 'Scanning…' : (s == null ? 'Run a scan' : 'Scan again')),
                    onPressed: _scanning ? null : _run,
                  ),
                ),
                for (final p in persons)
                  ListTile(
                    leading: _faceAvatar(p['thumbnailFaceId'], 24),
                    title: Text(_named(p['personName'])),
                    subtitle: Text(
                      '${p['flagged']} of ${p['faceCount']} faces may be '
                      '${[for (final o in p['suspectedOwners']) _named(o['ownerName'])].join(', ')}',
                    ),
                    trailing: PopupMenuButton<String>(
                      onSelected: (_) => _dismiss(p).catchError((e) {
                        if (context.mounted) snack(context, '$e');
                      }),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'dismiss', child: Text('Dismiss, they are fine')),
                      ],
                    ),
                    tileColor: p['recommendation'] == 'review-first' ? scheme.surfaceContainerLow : null,
                    onTap: () =>
                        Navigator.of(context)
                            .push(MaterialPageRoute(builder: (_) => _Review(person: p)))
                            .then((_) => _reload()),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// One person's flagged faces, grouped by who they look like. Selected faces get the chosen action.
class _Review extends StatefulWidget {
  const _Review({required this.person});
  final Map person;
  @override
  State<_Review> createState() => _ReviewState();
}

class _ReviewState extends State<_Review> {
  List _faces = const [];
  final _picked = <String>{};
  var _loading = true;
  Api get api => Api.current!;
  Map get p => widget.person;
  late final Map<String, Map> _owners = {for (final o in p['suspectedOwners']) o['ownerPersonId'] as String: o};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await api.get('$_repair/scan/person/${p['personId']}') as Map;
      if (!mounted) return;
      setState(() {
        _faces = r['flaggedFaces'] as List;
        _picked
          ..clear()
          ..addAll([for (final f in _faces) f['assetFaceId'] as String]);
        _loading = false;
      });
      if (_faces.isEmpty) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        snack(context, '$e');
      }
    }
  }

  List get _selected => _faces.where((f) => _picked.contains(f['assetFaceId'])).toList();
  List<String> _ids(List faces) => [for (final f in faces) f['assetFaceId'] as String];

  Future<void> _resolve(Map<String, Object> body, String done) async {
    setState(() => _loading = true);
    try {
      await api.post('$_repair/resolve', {'personId': p['personId'], ...body});
      if (mounted) snack(context, done);
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
    await _load();
  }

  Future<void> _moveToSuggested() {
    final groups = <String, List<String>>{};
    for (final f in _selected) {
      groups.putIfAbsent(f['suspectedOwnerId'], () => []).add(f['assetFaceId']);
    }
    return _resolve({
      'moveToPerson': [
        for (final g in groups.entries) {'destinationPersonId': g.key, 'faceIds': g.value},
      ],
    }, 'Moved ${_picked.length} faces');
  }

  Future<void> _moveToOther() async {
    var to = await pickPerson(context, 'Who are they?', exclude: p['personId'], allowNew: true);
    if (to == null || !mounted) return;
    if (to.isEmpty) {
      final name = await askText(context, 'New person', 'Name');
      if (name == null) return;
      to = await api.post('/people', {'name': name}) as Map;
    }
    await _resolve({
      'moveToPerson': [
        {'destinationPersonId': to['id'], 'faceIds': _ids(_selected)},
      ],
    }, 'Moved to ${personName(to) ?? 'the new person'}');
  }

  void _preview(Map f) => showDialog(
    context: context,
    builder: (context) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: Image.network(
        '${api.base}/api$_repair/faces/${f['assetFaceId']}/preview',
        headers: api.headers,
        fit: BoxFit.contain,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final byOwner = <String, List>{};
    for (final f in _faces) {
      byOwner.putIfAbsent(f['suspectedOwnerId'], () => []).add(f);
    }
    final none = _picked.isEmpty || _loading;
    return Scaffold(
      appBar: AppBar(
        title: Text(_named(p['personName'])),
        actions: [
          TextButton(
            onPressed: () =>
                setState(() => _picked.length == _faces.length ? _picked.clear() : _picked.addAll(_ids(_faces))),
            child: Text(_picked.length == _faces.length ? 'Select none' : 'Select all'),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Text(
                  'Tap faces to select them; hold one to see the photo.',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
                for (final g in byOwner.entries) ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: _faceAvatar(_owners[g.key]?['thumbnailFaceId'], 20),
                    title: Text('Looks like ${_named(_owners[g.key]?['ownerName'])}'),
                    subtitle: Text('${g.value.length} faces'),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final f in g.value)
                        GestureDetector(
                          onTap: () => setState(
                            () => _picked.contains(f['assetFaceId'])
                                ? _picked.remove(f['assetFaceId'])
                                : _picked.add(f['assetFaceId']),
                          ),
                          onLongPress: () => _preview(f),
                          child: Stack(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: _picked.contains(f['assetFaceId']) ? scheme.primary : Colors.transparent,
                                    width: 3,
                                  ),
                                ),
                                child: _faceAvatar(f['assetFaceId'], 34),
                              ),
                              if (_picked.contains(f['assetFaceId']))
                                Positioned(
                                  right: 0,
                                  top: 0,
                                  child: Icon(Icons.check_circle, color: scheme.primary, size: 22),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              FilledButton(
                onPressed: none ? null : _moveToSuggested,
                child: Text(
                  byOwner.length == 1 ? 'Move to ${_named(_owners[byOwner.keys.first]?['ownerName'])}' : 'Move',
                ),
              ),
              OutlinedButton(
                onPressed: none
                    ? null
                    : () => _resolve({'stay': _ids(_selected)}, 'Kept with ${_named(p['personName'])}'),
                child: const Text('Keep here'),
              ),
              TextButton(onPressed: none ? null : _moveToOther, child: const Text('Someone else…')),
              TextButton(
                onPressed: none ? null : () => _resolve({'detach': _ids(_selected)}, 'Removed from this person'),
                child: const Text('Not them'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Faces kept or locked by earlier reviews; undo puts them back into later scans.
class _Resolutions extends StatefulWidget {
  const _Resolutions();
  @override
  State<_Resolutions> createState() => _ResolutionsState();
}

class _ResolutionsState extends State<_Resolutions> {
  late Future<Map> _list = _load();
  Future<Map> _load() async => await Api.current!.get('$_repair/resolutions?size=200') as Map;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Decisions')),
    body: FadeFutureBuilder(
      future: _list,
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Text('${snap.error}'));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final list = snap.data!['resolutions'] as List;
        if (list.isEmpty) return const Center(child: Text('No decisions yet'));
        return ListView(
          children: [
            for (final r in list)
              ListTile(
                leading: _faceAvatar(r['assetFaceId'], 22),
                title: Text('${r['status'] == 'locked' ? 'Confirmed as' : 'Kept with'} ${_named(r['personName'])}'),
                subtitle: Text(DateTime.parse(r['createdAt']).toLocal().toString().substring(0, 16)),
                trailing: TextButton(
                  onPressed: () async {
                    try {
                      await Api.current!.post('$_repair/resolutions/remove', {
                        'verdictIds': [r['id']],
                      });
                      if (!mounted) return;
                      setState(() {
                        _list = _load();
                      });
                    } catch (e) {
                      if (context.mounted) snack(context, '$e');
                    }
                  },
                  child: const Text('Undo'),
                ),
              ),
          ],
        );
      },
    ),
  );
}
