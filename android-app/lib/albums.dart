import 'package:flutter/material.dart';

import 'actions.dart';
import 'api.dart';
import 'map.dart';
import 'motion.dart';
import 'timeline.dart';

void openAlbum(BuildContext context, Map a, {VoidCallback? onChanged}) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => AlbumPage(album: a))).then((_) => onChanged?.call());

/// An album's photos with its description. Menu: rename, description, map, sort order, delete.
class AlbumPage extends StatefulWidget {
  const AlbumPage({super.key, required this.album});
  final Map album;
  @override
  State<AlbumPage> createState() => _AlbumPageState();
}

class _AlbumPageState extends State<AlbumPage> {
  Map get a => widget.album;
  String get _id => a['id'];
  bool get _asc => a['order'] == 'asc';
  late var _timeline = _make();

  Timeline _make() => Timeline('albumId=$_id&order=${_asc ? 'asc' : 'desc'}', kind: Kind.album);

  Future<void> _patch(Map<String, Object?> body) => Api.current!.send('PATCH', '/albums/$_id', body);

  Future<void> _describe() async {
    final d = await askText(context, 'Album description', 'Description', '${a['description'] ?? ''}', true, true);
    if (d == null) return;
    await _patch({'description': d});
    a['description'] = d;
  }

  Future<void> _menu(String v) async {
    try {
      switch (v) {
        case 'rename':
          final name = await askText(context, 'Rename album', 'Album name', a['albumName']);
          if (name == null) return;
          await _patch({'albumName': name});
          a['albumName'] = name;
        case 'description':
          await _describe();
        case 'map':
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => MapPage(title: a['albumName'], source: '/albums/$_id/map-markers', scope: 'albumId=$_id'),
            ),
          );
        case 'order':
          a['order'] = _asc ? 'desc' : 'asc';
          await _patch({'order': a['order']});
          _timeline = _make();
        case 'delete':
          final ok = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text('Delete "${a['albumName']}"?'),
              content: const Text('The album goes away; its photos stay in your library.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
              ],
            ),
          );
          if (ok != true) return;
          await Api.current!.send('DELETE', '/albums/$_id');
          if (mounted) Navigator.pop(context);
          return;
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final description = '${a['description'] ?? ''}';
    final cover = a['albumThumbnailAssetId'] as String?;
    final api = Api.current!;
    return Scaffold(
      body: TimelineView(
        key: ObjectKey(_timeline),
        timeline: _timeline,
        title: Row(
          children: [
            if (cover != null) ...[
              Hero(
                tag: 'album-${a['id']}',
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox.square(dimension: 36, child: NetImage(api.thumb(cover), headers: api.headers)),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(child: Text(a['albumName'], overflow: TextOverflow.ellipsis)),
          ],
        ),
        header: AnimatedSize(
          duration: durMedium,
          curve: emphasized,
          child: description.isEmpty
              ? const SizedBox(width: double.infinity)
              : InkWell(
                  onTap: () => _menu('description'),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: Text(description, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  ),
                ),
        ),
        actions: [
          PopupMenuButton<String>(
            onSelected: _menu,
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'rename', child: Text('Rename album')),
              PopupMenuItem(
                value: 'description',
                child: Text(description.isEmpty ? 'Add description' : 'Edit description'),
              ),
              const PopupMenuItem(value: 'map', child: Text('Map')),
              PopupMenuItem(value: 'order', child: Text(_asc ? 'Newest first' : 'Oldest first')),
              const PopupMenuItem(value: 'delete', child: Text('Delete album')),
            ],
          ),
        ],
      ),
    );
  }
}
