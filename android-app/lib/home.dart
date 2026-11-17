import 'package:flutter/material.dart';

import 'api.dart';
import 'collections.dart';
import 'connect.dart';
import 'search.dart';
import 'settings.dart';
import 'timeline.dart';
import 'viewer.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.onDisconnect});
  final VoidCallback onDisconnect;
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  var _tab = 0;
  final _photos = Timeline('visibility=timeline&order=desc', home: true);

  @override
  void initState() {
    super.initState();
    revealInPhotos.addListener(_reveal);
  }

  @override
  void dispose() {
    revealInPhotos.removeListener(_reveal);
    super.dispose();
  }

  void _reveal() {
    final a = revealInPhotos.value;
    if (a == null) return;
    revealInPhotos.value = null;
    Navigator.of(context).popUntil((r) => r.isFirst);
    setState(() => _tab = 0);
    _photos.reveal(a);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Fade-through between tabs, as in Material apps; IndexedStack keeps each tab's scroll position
      body: TweenAnimationBuilder<double>(
        key: ValueKey(_tab),
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        builder: (context, v, child) => Opacity(
          opacity: v,
          child: Transform.scale(scale: 0.98 + v * 0.02, child: child),
        ),
        child: IndexedStack(
          index: _tab,
          children: [
            TimelineView(
              timeline: _photos,
              title: const Row(children: [FramesLogo(size: 24), SizedBox(width: 10), Text('Frames')]),
              header: ValueListenableBuilder(
                valueListenable: Settings.memories,
                builder: (context, on, _) => AnimatedSize(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOutCubic,
                  child: on ? const _Memories() : const SizedBox(width: double.infinity),
                ),
              ),
              actions: [
                const IndexChip(),
                IconButton(
                  icon: const Icon(Icons.settings_outlined),
                  tooltip: 'Settings',
                  onPressed: () =>
                      Navigator.of(context)
                          .push(MaterialPageRoute(builder: (_) => SettingsPage(onDisconnect: widget.onDisconnect))),
                ),
              ],
            ),
            const CollectionsPage(),
            const SearchPage(),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.photo_outlined), selectedIcon: Icon(Icons.photo), label: 'Photos'),
          NavigationDestination(
            icon: Icon(Icons.photo_library_outlined),
            selectedIcon: Icon(Icons.photo_library),
            label: 'Collections',
          ),
          NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
        ],
      ),
    );
  }
}

/// "On this day" cards above the timeline.
class _Memories extends StatefulWidget {
  const _Memories();
  @override
  State<_Memories> createState() => _MemoriesState();
}

class _MemoriesState extends State<_Memories> {
  final _future = Api.current!.get('/memories').catchError((_) => []);
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _future,
    builder: (context, snap) {
      final list = (snap.data as List? ?? []).where((m) => (m['assets'] as List).isNotEmpty).toList();
      if (list.isEmpty) return const SizedBox.shrink();
      final now = DateTime.now().year;
      return SizedBox(
        height: 196,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          itemCount: list.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (context, i) {
            final assets = [for (final a in list[i]['assets']) Asset.fromJson(a)];
            final year = list[i]['data']?['year'] as int?;
            final ago = year == null ? 'Memories' : (now - year == 1 ? '1 year ago' : '${now - year} years ago');
            return Cover(
              id: assets.first.id,
              width: 128,
              label: ago,
              onTap: () => Navigator.of(context).push(viewerRoute(Timeline.fixed(assets), assets.first.id)),
            );
          },
        ),
      );
    },
  );
}
