import 'package:flutter/material.dart';

import 'actions.dart';
import 'api.dart';
import 'cleanup.dart';
import 'map.dart';
import 'timeline.dart';

/// Any filtered timeline (album, person, place, tag...) on its own page.
Future<void> openCollection(
  BuildContext context,
  String title,
  String query, {
  Kind kind = Kind.library,
  List<Widget> actions = const [],
}) => Navigator.of(context).push(
  MaterialPageRoute(
    builder: (_) => Scaffold(
      body: TimelineView(
        timeline: Timeline(query, kind: kind),
        title: Text(title),
        actions: actions,
      ),
    ),
  ),
);

void _push(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

/// A rounded photo tile with a caption over a dark gradient.
class Cover extends StatelessWidget {
  const Cover({
    super.key,
    required this.id,
    this.width,
    required this.label,
    this.sub,
    required this.onTap,
    this.onLongPress,
  });
  final String? id;
  final double? width;
  final String label;
  final String? sub;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  @override
  Widget build(BuildContext context) {
    final api = Api.current!;
    return SizedBox(
      width: width,
      child: Material(
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(16),
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (id != null) Image.network(api.thumb(id!), headers: api.headers, fit: BoxFit.cover),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.center,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.black54],
                  ),
                ),
              ),
              Positioned(
                left: 12,
                right: 12,
                bottom: 10,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontVariations: semibold,
                      ),
                    ),
                    if (sub != null) Text(sub!, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class Section extends StatelessWidget {
  const Section(this.title, {super.key, this.onMore});
  final String title;
  final VoidCallback? onMore;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(16, 20, 8, onMore == null ? 8 : 0),
    child: Row(
      children: [
        Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
        if (onMore != null) TextButton(onPressed: onMore, child: const Text('See all')),
      ],
    ),
  );
}

String? _name(Map p) => (p['name'] as String?)?.isNotEmpty == true ? p['name'] as String : null;

/// A person's photos. Menu: name, merge with someone else, hide; selection can set the profile photo.
void openPerson(BuildContext context, Map p) {
  final id = p['id'];
  final api = Api.current!;
  Future<void> run(BuildContext context, Future<void> Function() fn) async {
    try {
      await fn();
    } catch (e) {
      if (context.mounted) snack(context, '$e');
    }
  }

  openCollection(
    context,
    _name(p) ?? 'Add a name',
    'personId=$id&order=desc',
    kind: Kind.person,
    actions: [
      Builder(
        builder: (context) => PopupMenuButton<String>(
          onSelected: (v) => run(context, () async {
            if (v == 'name') {
              final n = await askText(context, 'Name this person', 'Name', _name(p) ?? '');
              if (n == null) return;
              await api.put('/people/$id', {'name': n});
              p['name'] = n;
              if (context.mounted) snack(context, 'Named $n');
            } else if (v == 'merge') {
              final other = await pickPerson(context, 'Same person as…', exclude: id);
              if (other == null || !context.mounted) return;
              await api.post('/people/$id/merge', {
                'ids': [other['id']],
              });
              if (context.mounted) snack(context, 'Merged. Pull down to refresh.');
            } else {
              final hide = p['isHidden'] != true;
              await api.put('/people/$id', {'isHidden': hide});
              p['isHidden'] = hide;
              if (context.mounted) {
                snack(context, hide ? 'Hidden from People' : 'Shown in People again');
                if (hide) Navigator.pop(context);
              }
            }
          }),
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'name', child: Text('Edit name')),
            const PopupMenuItem(value: 'merge', child: Text('Merge with another person')),
            PopupMenuItem(value: 'hide', child: Text(p['isHidden'] == true ? 'Show in People' : 'Hide from People')),
          ],
        ),
      ),
    ],
  );
}

/// Bottom sheet listing people to pick from.
Future<Map?> pickPerson(BuildContext context, String title, {String? exclude}) async {
  final people = ((await Api.current!.get('/people?size=500') as Map)['people'] as List)
      .where((x) => x['id'] != exclude)
      .toList();
  if (!context.mounted) return null;
  return showModalBottomSheet<Map>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      builder: (context, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          Expanded(
            child: GridView.builder(
              controller: scroll,
              padding: const EdgeInsets.all(12),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 96, mainAxisExtent: 118),
              itemCount: people.length,
              itemBuilder: (context, i) => InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => Navigator.pop(context, people[i]),
                child: Column(
                  children: [
                    const SizedBox(height: 6),
                    _avatar(people[i], 34),
                    const SizedBox(height: 6),
                    Text(_name(people[i]) ?? 'No name', maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// An album's photos. Menu: rename, sort order, delete; selection can remove photos or set the cover.
void openAlbum(BuildContext context, Map a, {VoidCallback? onChanged}) {
  final id = a['id'];
  final asc = a['order'] == 'asc';
  openCollection(
    context,
    a['albumName'],
    'albumId=$id&order=${asc ? 'asc' : 'desc'}',
    kind: Kind.album,
    actions: [
      Builder(
        builder: (context) => PopupMenuButton<String>(
          onSelected: (v) async {
            final api = Api.current!;
            try {
              if (v == 'rename') {
                final name = await askText(context, 'Rename album', 'Album name', a['albumName']);
                if (name == null) return;
                await api.send('PATCH', '/albums/$id', {'albumName': name});
                a['albumName'] = name;
                if (context.mounted) snack(context, 'Renamed to $name');
              } else if (v == 'order') {
                a['order'] = asc ? 'desc' : 'asc';
                await api.send('PATCH', '/albums/$id', {'order': a['order']});
                if (!context.mounted) return;
                Navigator.pop(context);
                openAlbum(context, a, onChanged: onChanged);
              } else {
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
                await api.send('DELETE', '/albums/$id');
                if (context.mounted) Navigator.pop(context);
              }
              onChanged?.call();
            } catch (e) {
              if (context.mounted) snack(context, '$e');
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'rename', child: Text('Rename album')),
            PopupMenuItem(value: 'order', child: Text(asc ? 'Newest first' : 'Oldest first')),
            const PopupMenuItem(value: 'delete', child: Text('Delete album')),
          ],
        ),
      ),
    ],
  );
}

Widget _avatar(Map p, double r) {
  final api = Api.current!;
  return CircleAvatar(
    radius: r,
    backgroundImage: NetworkImage(api.person(p['id']), headers: api.headers),
  );
}

class PeopleRow extends StatelessWidget {
  const PeopleRow({super.key, required this.people});
  final List people;
  @override
  Widget build(BuildContext context) {
    if (people.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Section('People', onMore: () => _push(context, PeoplePage(people: people))),
        SizedBox(
          height: 112,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: people.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) => InkWell(
              borderRadius: BorderRadius.circular(40),
              onTap: () => openPerson(context, people[i]),
              child: SizedBox(
                width: 76,
                child: Column(
                  children: [
                    _avatar(people[i], 38),
                    const SizedBox(height: 6),
                    Text(
                      _name(people[i]) ?? 'Add a name',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class PeoplePage extends StatelessWidget {
  const PeoplePage({super.key, required this.people, this.hidden = false});
  final List people;
  final bool hidden;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(hidden ? 'Hidden people' : 'People'),
      actions: [
        if (!hidden)
          IconButton(
            icon: const Icon(Icons.visibility_off_outlined),
            tooltip: 'Hidden people',
            onPressed: () async {
              final all = (await Api.current!.get('/people?size=500&withHidden=true') as Map)['people'] as List;
              if (context.mounted) {
                _push(context, PeoplePage(people: all.where((p) => p['isHidden'] == true).toList(), hidden: true));
              }
            },
          ),
      ],
    ),
    body: GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 120,
        mainAxisExtent: 140,
        crossAxisSpacing: 8,
      ),
      itemCount: people.length,
      itemBuilder: (context, i) => InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => openPerson(context, people[i]),
        child: Column(
          children: [
            const SizedBox(height: 8),
            _avatar(people[i], 44),
            const SizedBox(height: 8),
            Text(_name(people[i]) ?? 'Add a name', maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(
              '${people[i]['numberOfAssets'] ?? ''}',
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    ),
  );
}

void _openPlace(BuildContext context, String city) =>
    openCollection(context, city, 'city=${Uri.encodeQueryComponent(city)}&order=desc');

class PlacesRow extends StatelessWidget {
  const PlacesRow({super.key, required this.places});

  /// Asset DTOs, one per city (cover photo), with exifInfo.city.
  final List places;
  @override
  Widget build(BuildContext context) {
    if (places.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Section('Places', onMore: () => _push(context, PlacesPage(places: places))),
        SizedBox(
          height: 128,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: places.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final city = places[i]['exifInfo']['city'] as String;
              return Cover(id: places[i]['id'], width: 128, label: city, onTap: () => _openPlace(context, city));
            },
          ),
        ),
      ],
    );
  }
}

class PlacesPage extends StatelessWidget {
  const PlacesPage({super.key, required this.places});
  final List places;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Places'),
      actions: [
        IconButton(
          icon: const Icon(Icons.map_outlined),
          tooltip: 'Map',
          onPressed: () => _push(context, const MapPage()),
        ),
      ],
    ),
    body: GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 200,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
      ),
      itemCount: places.length,
      itemBuilder: (context, i) {
        final city = places[i]['exifInfo']['city'] as String;
        return Cover(id: places[i]['id'], label: city, onTap: () => _openPlace(context, city));
      },
    ),
  );
}

/// The library's folders on the PC: subfolders on top, then this folder's photos.
class FolderPage extends StatefulWidget {
  const FolderPage({super.key, this.path});
  final String? path;
  @override
  State<FolderPage> createState() => _FolderPageState();
}

class _FolderPageState extends State<FolderPage> {
  late final _load = _fetch();

  Future<(String, List<String>, Timeline)> _fetch() async {
    final api = Api.current!;
    final all = (await api.get('/view/folder/unique-paths') as List).cast<String>();
    final root = widget.path ?? (all.isEmpty ? '' : all.first.split('/').first);
    final kids = {
      for (final p in all)
        if (p.startsWith('$root/')) p.substring(root.length + 1).split('/').first,
    }.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final assets = await api.get('/view/folder?path=${Uri.encodeQueryComponent(root)}') as List;
    return (root, kids, Timeline.fixed([for (final a in assets) Asset.fromJson(a)]));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _load,
    builder: (context, snap) {
      if (snap.hasError) {
        return Scaffold(
          appBar: AppBar(),
          body: Center(child: Text('${snap.error}')),
        );
      }
      if (!snap.hasData) {
        return Scaffold(
          appBar: AppBar(title: const Text('Folders')),
          body: const Center(child: CircularProgressIndicator()),
        );
      }
      final (root, kids, t) = snap.data!;
      return Scaffold(
        body: TimelineView(
          timeline: t,
          title: Text(root.split('/').last),
          header: Column(
            children: [
              for (final k in kids)
                ListTile(
                  leading: const Icon(Icons.folder_outlined),
                  title: Text(k),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _push(context, FolderPage(path: '$root/$k')),
                ),
              if (kids.isNotEmpty) const Divider(height: 1),
            ],
          ),
        ),
      );
    },
  );
}

class TagsPage extends StatelessWidget {
  const TagsPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Tags')),
    body: FutureBuilder(
      future: Api.current!.get('/tags'),
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Text('${snap.error}'));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final tags = (snap.data as List)..sort((a, b) => '${a['value']}'.compareTo('${b['value']}'));
        if (tags.isEmpty) return const Center(child: Text('No tags yet. Add them in Frames on your PC.'));
        return ListView(
          children: [
            for (final t in tags)
              ListTile(
                leading: const Icon(Icons.sell_outlined),
                title: Text('${t['value']}'),
                onTap: () => openCollection(context, '${t['name']}', 'tagId=${t['id']}&order=desc'),
              ),
          ],
        );
      },
    ),
  );
}

void openBin(BuildContext context) => openCollection(
  context,
  'Bin',
  'isTrashed=true&order=desc',
  kind: Kind.bin,
  actions: [
    Builder(
      builder: (context) => TextButton(
        onPressed: () async {
          final ok = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Empty Bin?'),
              content: const Text('Everything in the Bin is deleted from your PC for good.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Empty Bin')),
              ],
            ),
          );
          if (ok != true || !context.mounted) return;
          await Api.current!.post('/trash/empty', {});
          if (context.mounted) Navigator.pop(context);
        },
        child: const Text('Empty'),
      ),
    ),
  ],
);

class CollectionsPage extends StatefulWidget {
  const CollectionsPage({super.key});
  @override
  State<CollectionsPage> createState() => _CollectionsPageState();
}

class _CollectionsPageState extends State<CollectionsPage> {
  late Future<List> _data = _fetch();

  static Future<List> _fetch() {
    final api = Api.current!;
    Future<dynamic> safe(Future<dynamic> f, dynamic empty) => f.catchError((_) => empty);
    return Future.wait([
      safe(api.get('/people?size=500'), {'people': []}),
      safe(api.get('/search/cities'), []),
      safe(api.get('/albums'), []),
    ]);
  }

  Future<void> _reload() async {
    setState(() => _data = _fetch());
    await _data;
  }

  Future<void> _newAlbum() async {
    final name = await askText(context, 'New album', 'Album name');
    if (name == null) return;
    await Api.current!.post('/albums', {'albumName': name});
    await _reload();
  }

  Future<void> _albumMenu(Map a) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Rename album'),
              onTap: () => Navigator.pop(context, 'rename'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Delete album'),
              subtitle: const Text('The photos stay in your library'),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    try {
      if (choice == 'rename') {
        final name = await askText(context, 'Rename album', 'Album name', a['albumName']);
        if (name == null) return;
        await Api.current!.send('PATCH', '/albums/${a['id']}', {'albumName': name});
      } else {
        await Api.current!.send('DELETE', '/albums/${a['id']}');
      }
      await _reload();
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final shortcuts = <(IconData, String, VoidCallback)>[
      (Icons.star_border, 'Favourites', () => openCollection(context, 'Favourites', 'isFavorite=true&order=desc')),
      (
        Icons.play_circle_outline,
        'Videos',
        () => openCollection(context, 'Videos', 'type=VIDEO&visibility=timeline&order=desc'),
      ),
      (Icons.map_outlined, 'Map', () => _push(context, const MapPage())),
      (Icons.folder_outlined, 'Folders', () => _push(context, const FolderPage())),
      (Icons.sell_outlined, 'Tags', () => _push(context, const TagsPage())),
      (
        Icons.archive_outlined,
        'Archive',
        () => openCollection(context, 'Archive', 'visibility=archive&order=desc', kind: Kind.archive),
      ),
      (Icons.delete_outline, 'Bin', () => openBin(context)),
      (Icons.cleaning_services_outlined, 'Free up space', () => _push(context, const CleanupPage())),
    ];
    final scheme = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: _reload,
      child: FutureBuilder(
        future: _data,
        builder: (context, snap) {
          final [people, places, albums] =
              snap.data ??
              [
                {'people': []},
                [],
                [],
              ];
          return CustomScrollView(
            slivers: [
              const SliverAppBar(floating: true, title: Text('Collections')),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                sliver: SliverGrid.count(
                  crossAxisCount: 4,
                  childAspectRatio: 0.95,
                  children: [
                    for (final (icon, label, onTap) in shortcuts)
                      InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: onTap,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: scheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Icon(icon, color: scheme.onSecondaryContainer),
                            ),
                            const SizedBox(height: 6),
                            Text(label, style: Theme.of(context).textTheme.labelMedium),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              if (snap.connectionState != ConnectionState.done)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                )
              else ...[
                SliverToBoxAdapter(child: PeopleRow(people: (people as Map)['people'] as List)),
                SliverToBoxAdapter(child: PlacesRow(places: places as List)),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 20, 8, 0),
                    child: Row(
                      children: [
                        Expanded(child: Text('Albums', style: Theme.of(context).textTheme.titleMedium)),
                        TextButton.icon(
                          onPressed: _newAlbum,
                          icon: const Icon(Icons.add),
                          label: const Text('New album'),
                        ),
                      ],
                    ),
                  ),
                ),
                if ((albums as List).isEmpty)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No albums yet. Select photos and choose "Add to album", or tap New album.'),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    sliver: SliverGrid.builder(
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 220,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                      ),
                      itemCount: albums.length,
                      itemBuilder: (context, i) {
                        final a = albums[i];
                        final n = a['assetCount'];
                        return Cover(
                          id: a['albumThumbnailAssetId'],
                          label: a['albumName'],
                          sub: '$n item${n == 1 ? '' : 's'}',
                          onTap: () => openAlbum(context, a, onChanged: _reload),
                          onLongPress: () => _albumMenu(a),
                        );
                      },
                    ),
                  ),
              ],
              SliverToBoxAdapter(child: SizedBox(height: 32 + MediaQuery.paddingOf(context).bottom)),
            ],
          );
        },
      ),
    );
  }
}
