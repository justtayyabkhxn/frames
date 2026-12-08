import 'package:flutter/material.dart';

import 'api.dart';
import 'collections.dart';
import 'connect.dart';
import 'memories.dart';
import 'motion.dart';
import 'search.dart';
import 'settings.dart';
import 'timeline.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.onDisconnect});
  final VoidCallback onDisconnect;
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  var _tab = 0;
  final _photos = Timeline('visibility=timeline&order=desc', home: true);
  final _stack = GlobalKey();

  @override
  void initState() {
    super.initState();
    Timeline.photos = _photos;
    revealInPhotos.addListener(_reveal);
  }

  @override
  void dispose() {
    if (Timeline.photos == _photos) Timeline.photos = null;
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
      // Fade-through between tabs, as in Material apps. The GlobalKey moves the IndexedStack into each new fade,
      // so every tab keeps its state (scroll position, selection, search)
      body: TweenAnimationBuilder<double>(
        key: ValueKey(_tab),
        tween: Tween(begin: 0, end: 1),
        duration: animDur(context, durMedium),
        curve: emphasized,
        builder: (context, v, child) => Opacity(
          opacity: v,
          child: Transform.scale(scale: 0.98 + v * 0.02, child: child),
        ),
        child: IndexedStack(
          key: _stack,
          index: _tab,
          // Hidden tabs stay mounted: only the shown one's heroes may fly
          children: [
            HeroMode(
              enabled: _tab == 0,
              child: TimelineView(
                timeline: _photos,
                title: const Row(
                  children: [
                    FramesLogo(size: 24),
                    SizedBox(width: 10),
                    // The wordmark is the one place weight 700 is used
                    Text(
                      'Frames',
                      style: TextStyle(fontWeight: FontWeight.w700, fontVariations: [FontVariation('wght', 700)]),
                    ),
                  ],
                ),
                header: ValueListenableBuilder(
                  valueListenable: Settings.memories,
                  builder: (context, on, _) => AnimatedSize(
                    duration: animDur(context, durMedium),
                    curve: emphasized,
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
            ),
            HeroMode(
              enabled: _tab == 1,
              child: CollectionsPage(active: _tab == 1),
            ),
            HeroMode(enabled: _tab == 2, child: const SearchPage()),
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
      return SizedBox(
        height: 196,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          itemCount: list.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (context, i) {
            return Cover(
              id: list[i]['assets'][0]['id'],
              hero: 'memory-$i',
              overlay: true,
              width: 128,
              label: memoryTitle(list[i]),
              onTap: () => Navigator.of(context).push(memoryRoute(list, i)),
            );
          },
        ),
      );
    },
  );
}
