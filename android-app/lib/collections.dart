import 'dart:math';

import 'package:flutter/material.dart';

import 'actions.dart';
import 'albums.dart';
import 'api.dart';
import 'cleanup.dart';
import 'map.dart';
import 'motion.dart';
import 'people.dart';
import 'timeline.dart';
import 'widgets.dart';

export 'albums.dart';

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

/// A cover (album, place): a rounded square photo with its name and count below. With `overlay`, the name sits
/// on the photo over a dark gradient instead (memory cards).
class Cover extends StatelessWidget {
  const Cover({
    super.key,
    required this.id,
    this.width,
    required this.label,
    this.sub,
    required this.onTap,
    this.onLongPress,
    this.hero,
    this.overlay = false,
  });
  final String? id;
  final Object? hero;
  final double? width;
  final String label;
  final String? sub;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool overlay;

  /// Height of a cover `w` wide with its captions, which grow with the font size.
  static double extent(BuildContext context, double w, {bool sub = false}) {
    final text = Theme.of(context).textTheme;
    return w + 12 + lineHeight(context, text.titleSmall) + (sub ? lineHeight(context, text.bodySmall) : 0);
  }

  @override
  Widget build(BuildContext context) {
    final api = Api.current!;
    final theme = Theme.of(context);
    Widget? image = id == null ? null : NetImage(api.thumb(id!), headers: api.headers);
    if (image != null && hero != null) image = Hero(tag: hero!, child: image);
    final photo = Material(
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(overlay ? 16 : 12),
      color: theme.colorScheme.surfaceContainerHighest,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ?image,
            if (overlay) ...[
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.center,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.black.withValues(alpha: 0.6)],
                  ),
                ),
              ),
              Positioned(
                left: 12,
                right: 12,
                bottom: 10,
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(color: Colors.white),
                ),
              ),
            ],
          ],
        ),
      ),
    );
    return RepaintBoundary(
      child: SizedBox(
        width: width,
        child: overlay
            ? photo
            : GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                onLongPress: onLongPress,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: photo),
                    const SizedBox(height: 8),
                    Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                    if (sub != null)
                      Text(
                        sub!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}

/// Covers in rows of two or more (by width), each row tall enough for its captions.
SliverGridDelegate coverGrid(BuildContext context, {bool sub = false}) {
  final width = MediaQuery.sizeOf(context).width - 32;
  final cols = max(2, width ~/ 200);
  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: cols,
    mainAxisSpacing: 16,
    crossAxisSpacing: 12,
    mainAxisExtent: Cover.extent(context, (width - 12 * (cols - 1)) / cols, sub: sub),
  );
}

class Section extends StatelessWidget {
  const Section(this.title, {super.key, this.onMore});
  final String title;
  final VoidCallback? onMore;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(16, 24, 8, onMore == null ? 12 : 4),
    child: Row(
      children: [
        Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
        if (onMore != null) TextButton(onPressed: onMore, child: const Text('View all')),
      ],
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
          height: Cover.extent(context, 128),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: places.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              final city = places[i]['exifInfo']['city'] as String;
              return Entrance(
                index: i,
                child: Cover(id: places[i]['id'], width: 128, label: city, onTap: () => _openPlace(context, city)),
              );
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
    body: places.isEmpty
        ? EmptyState(
            icon: Icons.place_outlined,
            title: 'No places yet',
            message: 'Photos with a location show up here, grouped by city.',
            action: 'Open the map',
            onAction: () => _push(context, const MapPage()),
          )
        : GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: coverGrid(context),
            itemCount: places.length,
            itemBuilder: (context, i) {
              final city = places[i]['exifInfo']['city'] as String;
              return Entrance(
                index: i,
                child: Cover(id: places[i]['id'], label: city, onTap: () => _openPlace(context, city)),
              );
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
  Widget build(BuildContext context) => FadeFutureBuilder(
    future: _load,
    builder: (context, snap) {
      if (snap.hasError) {
        return Scaffold(
          appBar: AppBar(title: const Text('Folders')),
          body: EmptyState(icon: Icons.cloud_off_outlined, title: "Couldn't load folders", message: '${snap.error}'),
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
    body: FadeFutureBuilder(
      future: Api.current!.get('/tags'),
      builder: (context, snap) {
        if (snap.hasError) {
          return EmptyState(icon: Icons.cloud_off_outlined, title: "Couldn't load tags", message: '${snap.error}');
        }
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final tags = (snap.data as List)..sort((a, b) => '${a['value']}'.compareTo('${b['value']}'));
        if (tags.isEmpty) {
          return const EmptyState(
            icon: Icons.sell_outlined,
            title: 'No tags yet',
            message: 'Add tags from a photo\'s details, or in Frames on your PC.',
          );
        }
        return ListView(
          children: [
            for (final (i, t) in tags.indexed)
              Entrance(
                index: i,
                child: ListTile(
                  leading: const Icon(Icons.sell_outlined),
                  title: Text('${t['value']}'),
                  onTap: () => openCollection(context, '${t['name']}', 'tagId=${t['id']}&order=desc'),
                ),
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
          final ok = await confirm(
            context,
            'Empty Bin?',
            'Everything in the Bin is deleted from your PC for good.',
            'Empty Bin',
            danger: true,
          );
          if (!ok || !context.mounted) return;
          try {
            await Api.current!.post('/trash/empty', {});
            if (context.mounted) Navigator.pop(context);
          } catch (e) {
            if (context.mounted) snack(context, '$e');
          }
        },
        child: const Text('Empty'),
      ),
    ),
  ],
);

class CollectionsPage extends StatefulWidget {
  const CollectionsPage({super.key, required this.active});

  /// The tab is shown. Coming back to it refreshes quietly: albums may have been added from Photos.
  final bool active;
  @override
  State<CollectionsPage> createState() => _CollectionsPageState();
}

class _CollectionsPageState extends State<CollectionsPage> {
  late Future<List> _data = _fetch();

  @override
  void didUpdateWidget(CollectionsPage old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _reload();
  }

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
    setState(() {
      _data = _fetch();
    });
    await _data;
  }

  Future<void> _newAlbum() async {
    final name = await askText(context, 'New album', 'Album name');
    if (name == null) return;
    try {
      await Api.current!.post('/albums', {'albumName': name});
      await _reload();
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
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
    final text = Theme.of(context).textTheme;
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
          final tiles = <(IconData, String, VoidCallback)>[
            (
              Icons.favorite_border,
              'Favourites',
              () => openCollection(context, 'Favourites', 'isFavorite=true&order=desc'),
            ),
            (
              Icons.schedule,
              'Recently added',
              () => openCollection(context, 'Recently added', 'visibility=timeline&order=desc&orderBy=createdAt'),
            ),
            (Icons.place_outlined, 'Places', () => _push(context, PlacesPage(places: places as List))),
            (
              Icons.play_circle_outline,
              'Videos',
              () => openCollection(context, 'Videos', 'type=VIDEO&visibility=timeline&order=desc'),
            ),
            (Icons.sell_outlined, 'Tags', () => _push(context, const TagsPage())),
            (Icons.folder_outlined, 'Folders', () => _push(context, const FolderPage())),
            (
              Icons.archive_outlined,
              'Archive',
              () => openCollection(context, 'Archive', 'visibility=archive&order=desc', kind: Kind.archive),
            ),
            (Icons.delete_outline, 'Bin', () => openBin(context)),
          ];
          Widget tile((IconData, String, VoidCallback) t) => Expanded(
            child: Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: t.$3,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
                  child: Column(
                    children: [
                      Icon(t.$1),
                      const SizedBox(height: 8),
                      Text(t.$2, maxLines: 2, textAlign: TextAlign.center, style: text.labelLarge),
                    ],
                  ),
                ),
              ),
            ),
          );
          // A reload keeps showing the old data (and scroll position) until the new data arrives
          return EntranceScope(
            key: ValueKey(snap.hasData),
            child: CustomScrollView(
              slivers: [
                const SliverAppBar(floating: true, title: Text('Collections')),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  sliver: SliverList.list(
                    children: [
                      for (var r = 0; r < tiles.length; r += 4)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (var i = r; i < r + 4; i++) ...[
                                  if (i > r) const SizedBox(width: 8),
                                  tile(tiles[i]),
                                ],
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                SliverToBoxAdapter(
                  child: GroupCard(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.map_outlined),
                        title: const Text('Map'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _push(context, const MapPage()),
                      ),
                      ListTile(
                        leading: const Icon(Icons.cleaning_services_outlined),
                        title: const Text('Free up space'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _push(context, const CleanupPage()),
                      ),
                    ],
                  ),
                ),
                if (!snap.hasData)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  )
                else ...[
                  SliverToBoxAdapter(child: PeopleRow(people: (people as Map)['people'] as List, hero: true)),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 24, 8, 4),
                      child: Row(
                        children: [
                          Expanded(child: Text('Albums', style: text.titleLarge)),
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
                    SliverToBoxAdapter(
                      child: EmptyState(
                        icon: Icons.photo_album_outlined,
                        title: 'No albums yet',
                        message: 'Select photos and choose "Add to album".',
                        action: 'New album',
                        onAction: _newAlbum,
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      sliver: SliverGrid.builder(
                        gridDelegate: coverGrid(context, sub: true),
                        itemCount: albums.length,
                        itemBuilder: (context, i) {
                          final a = albums[i];
                          final n = a['assetCount'];
                          return Entrance(
                            index: i,
                            child: Cover(
                              id: a['albumThumbnailAssetId'],
                              hero: 'album-${a['id']}',
                              label: a['albumName'],
                              sub: '$n item${n == 1 ? '' : 's'}',
                              onTap: () => openAlbum(context, a, onChanged: _reload),
                              onLongPress: () => _albumMenu(a),
                            ),
                          );
                        },
                      ),
                    ),
                ],
                SliverToBoxAdapter(child: SizedBox(height: 32 + MediaQuery.paddingOf(context).bottom)),
              ],
            ),
          );
        },
      ),
    );
  }
}
