import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'edit.dart';
import 'people.dart';
import 'timeline.dart';

/// What a selection can do depends on where it is: the library, the Archive or the Bin.
enum Kind { library, archive, bin, album, person }

class Act {
  const Act(this.label, this.icon, this.run, {this.on, this.onIcon});
  final String label;
  final IconData icon;
  final IconData? onIcon;
  final bool Function(List<Asset>)? on;
  final Future<void> Function(BuildContext, Timeline, List<Asset>) run;
  IconData iconFor(List<Asset> a) => on?.call(a) == true ? onIcon! : icon;
}

/// The first three show as buttons (the viewer's bottom bar), the rest in the menu.
List<Act> actionsFor(Timeline t) => switch (t.kind) {
  Kind.bin => const [_restore, _deleteForever],
  Kind.archive => const [_unarchive, _share, _bin, _download, _album, ...editActs],
  Kind.album => const [_favorite, _share, _removeFromAlbum, _download, _albumCover, _bin, _archive, ...editActs],
  Kind.person => const [_favorite, _share, _bin, _download, _album, moveToPerson, _personCover, _archive, ...editActs],
  Kind.library => const [_favorite, _share, _bin, _download, _album, _archive, ...editActs],
};

void snack(BuildContext context, String text) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

List<String> _ids(List<Asset> a) => [for (final x in a) x.id];
String _n(List<Asset> a) => a.length == 1 ? '1 item' : '${a.length} items';

/// With `danger`, the action is error-coloured (it removes something).
Future<bool> confirm(BuildContext context, String title, String body, String ok, {bool danger = false}) async {
  final scheme = Theme.of(context).colorScheme;
  return await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(
              style: danger ? FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError) : null,
              onPressed: () => Navigator.pop(context, true),
              child: Text(ok),
            ),
          ],
        ),
      ) ??
      false;
}

const _favorite = Act('Favourite', Icons.favorite_border, _setFavorite, on: _allFavorite, onIcon: Icons.favorite);
bool _allFavorite(List<Asset> a) => a.isNotEmpty && a.every((x) => x.favorite);
Future<void> _setFavorite(BuildContext context, Timeline t, List<Asset> a) async {
  final fav = !_allFavorite(a);
  HapticFeedback.lightImpact();
  // Shown at once; put back if the PC refuses
  final before = [for (final x in a) x.favorite];
  for (final x in a) {
    x.favorite = fav;
  }
  t.touch();
  try {
    await Api.current!.put('/assets/favorites', {'ids': _ids(a), 'isFavorite': fav});
  } catch (_) {
    for (final (i, x) in a.indexed) {
      x.favorite = before[i];
    }
    t.touch();
    rethrow;
  }
}

const _bin = Act('Delete', Icons.delete_outline, _toBin);
Future<void> _toBin(BuildContext context, Timeline t, List<Asset> a) async {
  if (!await confirm(
    context,
    'Move ${_n(a)} to the Bin?',
    'They go to the Bin in Frames on your PC, where you can restore them.',
    'Move to Bin',
    danger: true,
  )) {
    return;
  }
  await Api.current!.delete('/assets', {'ids': _ids(a)});
  t.remove(_ids(a).toSet());
  if (!t.home) Timeline.photos?.refresh();
  if (context.mounted) snack(context, '${_n(a)} moved to the Bin');
}

const _deleteForever = Act('Delete forever', Icons.delete_forever_outlined, _purge);
Future<void> _purge(BuildContext context, Timeline t, List<Asset> a) async {
  if (!await confirm(
    context,
    'Delete ${_n(a)} forever?',
    'They are removed from your PC for good.',
    'Delete forever',
    danger: true,
  )) {
    return;
  }
  await Api.current!.delete('/assets', {'ids': _ids(a)});
  t.remove(_ids(a).toSet());
}

const _restore = Act('Restore', Icons.restore, _doRestore);
Future<void> _doRestore(BuildContext context, Timeline t, List<Asset> a) async {
  final r = await Api.current!.post('/trash/restore/assets', {'ids': _ids(a)}) as Map;
  Timeline.photos?.refresh();
  // The PC skips what it can't restore (drive unplugged, file in use): show the Bin as it is now
  if (r['count'] != a.length) {
    await t.init();
    throw ApiError('${r['count']} of ${_n(a)} restored');
  }
  t.remove(_ids(a).toSet());
  if (context.mounted) snack(context, '${_n(a)} restored');
}

const _archive = Act('Archive', Icons.archive_outlined, _toArchive);
Future<void> _toArchive(BuildContext context, Timeline t, List<Asset> a) => _visibility(context, t, a, true);
const _unarchive = Act('Unarchive', Icons.unarchive_outlined, _fromArchive);
Future<void> _fromArchive(BuildContext context, Timeline t, List<Asset> a) => _visibility(context, t, a, false);
Future<void> _visibility(BuildContext context, Timeline t, List<Asset> a, bool archive) async {
  await Api.current!.put('/assets', {'ids': _ids(a), 'visibility': archive ? 'archive' : 'timeline'});
  t.remove(_ids(a).toSet());
  if (!t.home) Timeline.photos?.refresh();
  if (context.mounted) snack(context, archive ? '${_n(a)} archived' : '${_n(a)} back in Photos');
}

const _album = Act('Add to album', Icons.add_to_photos_outlined, addToAlbum);
Future<void> addToAlbum(BuildContext context, Timeline t, List<Asset> a) async {
  final albums = (await Api.current!.get('/albums') as List).cast<Map<String, dynamic>>();
  if (!context.mounted) return;
  final picked = await showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      builder: (context, scroll) => ListView(
        controller: scroll,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('Add to album', style: Theme.of(context).textTheme.titleLarge),
          ),
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.add)),
            title: const Text('New album'),
            onTap: () => Navigator.pop(context, <String, dynamic>{}),
          ),
          for (final al in albums)
            ListTile(
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox.square(
                  dimension: 40,
                  child: al['albumThumbnailAssetId'] == null
                      ? const Icon(Icons.photo_album_outlined)
                      : Image.network(
                          Api.current!.thumb(al['albumThumbnailAssetId']),
                          headers: Api.current!.headers,
                          fit: BoxFit.cover,
                        ),
                ),
              ),
              title: Text(al['albumName']),
              subtitle: Text('${al['assetCount']} items'),
              onTap: () => Navigator.pop(context, al),
            ),
        ],
      ),
    ),
  );
  if (picked == null || !context.mounted) return;
  if (picked.isEmpty) {
    final name = await askText(context, 'New album', 'Album name');
    if (name == null) return;
    await Api.current!.post('/albums', {'albumName': name, 'assetIds': _ids(a)});
    if (context.mounted) snack(context, 'Added to $name');
  } else {
    await Api.current!.put('/albums/${picked['id']}/assets', {'ids': _ids(a)});
    if (context.mounted) snack(context, 'Added to ${picked['albumName']}');
  }
}

/// A one-line (or multi-line) text dialog. Null when cancelled; empty only with `allowEmpty`.
Future<String?> askText(
  BuildContext context,
  String title,
  String label, [
  String initial = '',
  bool multiline = false,
  bool allowEmpty = false,
]) {
  final c = TextEditingController(text: initial);
  String? result(String v) => v.trim().isEmpty && !allowEmpty ? null : v.trim();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: c,
        autofocus: true,
        minLines: 1,
        maxLines: multiline ? 6 : 1,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(labelText: label),
        onSubmitted: multiline ? null : (v) => Navigator.pop(context, result(v)),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, result(c.text)), child: const Text('Save')),
      ],
    ),
  );
}

const _download = Act('Download', Icons.download_outlined, download);
const _save = MethodChannel('frames/save');

/// Saves the originals into the phone's gallery (Pictures/Frames, Movies/Frames).
Future<void> download(BuildContext context, Timeline t, List<Asset> a) async {
  final api = Api.current!;
  var done = 0;
  snack(context, 'Downloading ${_n(a)}…');
  for (final x in a) {
    try {
      final info = await api.get('/assets/${x.id}') as Map<String, dynamic>;
      await _save.invokeMethod('save', {
        'url': '${api.base}/api/assets/${x.id}/original',
        'key': api.key,
        'name': info['originalFileName'] ?? '${x.id}.jpg',
      });
      done++;
    } catch (e) {
      if (context.mounted) snack(context, 'Could not download: ${e is PlatformException ? e.message : e}');
    }
  }
  if (done > 0 && context.mounted) {
    snack(context, done == 1 ? 'Saved to your phone\'s gallery' : '$done items saved to your phone\'s gallery');
  }
}

const _share = Act('Share', Icons.share_outlined, share);

/// Downloads the originals on the phone, then Android's share sheet (WhatsApp, Gmail...).
Future<void> share(BuildContext context, Timeline t, List<Asset> a) async {
  final api = Api.current!;
  snack(context, a.length == 1 ? 'Preparing to share…' : 'Preparing ${a.length} items to share…');
  final seen = <String, int>{};
  try {
    final items = [
      for (final x in a)
        {
          'url': '${api.base}/api/assets/${x.id}/original',
          'name': _shareName(
            seen,
            ((await api.get('/assets/${x.id}')) as Map)['originalFileName'] as String? ?? '${x.id}.jpg',
          ),
        },
    ];
    await _save.invokeMethod('share', {'key': api.key, 'items': items});
    if (context.mounted) ScaffoldMessenger.of(context).hideCurrentSnackBar();
  } catch (e) {
    if (context.mounted) snack(context, 'Could not share: ${e is PlatformException ? e.message : e}');
  }
}

/// The phone downloads shared files into one folder: each name must be a plain file name, used once.
String _shareName(Map<String, int> seen, String name) {
  final plain = name.replaceAll(RegExp(r'[/\\]'), '_');
  final n = seen[plain] = (seen[plain] ?? 0) + 1;
  return n == 1 ? plain : '($n) $plain';
}

const _removeFromAlbum = Act('Remove from album', Icons.remove_circle_outline, _remove);
Future<void> _remove(BuildContext context, Timeline t, List<Asset> a) async {
  await Api.current!.delete('/albums/${t.param('albumId')}/assets', {'ids': _ids(a)});
  t.remove(_ids(a).toSet());
  if (context.mounted) snack(context, '${_n(a)} removed from the album (still in your library)');
}

const _albumCover = Act('Use as album cover', Icons.photo_size_select_actual_outlined, _setAlbumCover);
Future<void> _setAlbumCover(BuildContext context, Timeline t, List<Asset> a) async {
  await Api.current!.send('PATCH', '/albums/${t.param('albumId')}', {'albumThumbnailAssetId': a.first.id});
  if (context.mounted) snack(context, 'Album cover changed');
}

const _personCover = Act('Use as profile photo', Icons.face_retouching_natural_outlined, _setPersonCover);
Future<void> _setPersonCover(BuildContext context, Timeline t, List<Asset> a) async {
  await Api.current!.put('/people/${t.param('personId')}', {'featureFaceAssetId': a.first.id});
  evictAvatar(t.param('personId')!);
  if (context.mounted) snack(context, 'Profile photo changed');
}
