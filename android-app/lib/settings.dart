import 'dart:async';

import 'package:flutter/material.dart';

import 'actions.dart';
import 'api.dart';

String formatBytes(num n) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var i = 0;
  var v = n.toDouble();
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(v >= 100 || i == 0 ? 0 : 1)} ${units[i]}';
}

/// The PC's library scan, polled while someone is looking.
class IndexStatus extends ChangeNotifier {
  IndexStatus._();
  static final instance = IndexStatus._();

  Map<String, dynamic> value = const {};
  Timer? _timer;
  var _watchers = 0;

  String get phase => value['phase'] ?? 'idle';
  bool get busy => phase != 'idle';
  double? get progress {
    final total = (value['total'] as num?) ?? 0;
    return phase == 'indexing' && total > 0 ? ((value['done'] as num?) ?? 0) / total : null;
  }

  String get label => switch (phase) {
    'scanning' => 'Looking for new photos… ${value['found'] ?? 0} found',
    'indexing' => 'Indexing ${value['done'] ?? 0} of ${value['total'] ?? 0}',
    _ => '${value['count'] ?? 0} photos and videos',
  };

  Future<void> refresh() async {
    try {
      value = await Api.current!.get('/frames/status') as Map<String, dynamic>;
      notifyListeners();
    } catch (_) {}
  }

  void watch() {
    if (_watchers++ == 0) {
      refresh();
      _timer = Timer.periodic(const Duration(seconds: 3), (_) => refresh());
    }
  }

  void unwatch() {
    if (--_watchers == 0) _timer?.cancel();
  }

  Future<void> rescan() async {
    await Api.current!.post('/apps/memories/api/frames/rescan', {});
    await refresh();
  }
}

/// Small pill in the Photos top bar while the PC is scanning or indexing.
class IndexChip extends StatefulWidget {
  const IndexChip({super.key});
  @override
  State<IndexChip> createState() => _IndexChipState();
}

class _IndexChipState extends State<IndexChip> {
  final s = IndexStatus.instance;
  @override
  void initState() {
    super.initState();
    s.watch();
  }

  @override
  void dispose() {
    s.unwatch();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: s,
    builder: (context, _) => AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: !s.busy
          ? const SizedBox.shrink()
          : Padding(
              key: const ValueKey('busy'),
              padding: const EdgeInsets.only(right: 4),
              child: SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2.5, value: s.progress),
              ),
            ),
    ),
  );
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.onDisconnect});
  final VoidCallback onDisconnect;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final s = IndexStatus.instance;

  @override
  void initState() {
    super.initState();
    s.watch();
  }

  @override
  void dispose() {
    s.unwatch();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    Widget head(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Text(t, style: text.titleSmall?.copyWith(color: scheme.primary)),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          head('Your PC'),
          ListTile(
            leading: const Icon(Icons.computer_outlined),
            title: const Text('Connected'),
            subtitle: Text(Api.current!.base),
          ),
          ListenableBuilder(
            listenable: s,
            builder: (context, _) => Column(
              children: [
                ListTile(
                  leading: Icon(s.busy ? Icons.sync : Icons.photo_library_outlined),
                  title: Text(s.busy ? 'Updating your library' : 'Library up to date'),
                  subtitle: Text(s.label),
                ),
                if (s.busy)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(72, 0, 24, 12),
                    child: LinearProgressIndicator(value: s.progress, borderRadius: BorderRadius.circular(4)),
                  ),
                ListTile(
                  leading: const Icon(Icons.refresh),
                  title: const Text('Rescan library'),
                  subtitle: const Text('Finds photos you copied into the folder on your PC'),
                  enabled: !s.busy,
                  onTap: () async {
                    try {
                      await s.rescan();
                    } catch (e) {
                      if (context.mounted) snack(context, '$e');
                    }
                  },
                ),
              ],
            ),
          ),
          head('Appearance'),
          ValueListenableBuilder(
            valueListenable: Settings.theme,
            builder: (context, mode, _) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(value: ThemeMode.system, icon: Icon(Icons.brightness_auto), label: Text('System')),
                  ButtonSegment(value: ThemeMode.light, icon: Icon(Icons.light_mode_outlined), label: Text('Light')),
                  ButtonSegment(value: ThemeMode.dark, icon: Icon(Icons.dark_mode_outlined), label: Text('Dark')),
                ],
                selected: {mode},
                onSelectionChanged: (v) => Settings.setTheme(v.first),
              ),
            ),
          ),
          ValueListenableBuilder(
            valueListenable: Settings.memories,
            builder: (context, on, _) => SwitchListTile(
              secondary: const Icon(Icons.auto_awesome_outlined),
              title: const Text('Memories'),
              subtitle: const Text('"Years ago" cards above your photos'),
              value: on,
              onChanged: Settings.setMemories,
            ),
          ),
          ValueListenableBuilder(
            valueListenable: Settings.slideshow,
            builder: (context, s, _) => ListTile(
              leading: const Icon(Icons.slideshow_outlined),
              title: const Text('Slideshow'),
              subtitle: Text('$s seconds per photo'),
              trailing: DropdownButton<int>(
                value: s,
                underline: const SizedBox.shrink(),
                items: [for (final n in const [3, 5, 8, 15]) DropdownMenuItem(value: n, child: Text('${n}s'))],
                onChanged: (v) => Settings.setSlideshow(v!),
              ),
            ),
          ),
          head('Connection'),
          ListTile(
            leading: Icon(Icons.link_off, color: scheme.error),
            title: Text('Disconnect', style: TextStyle(color: scheme.error)),
            subtitle: const Text('Pair again by scanning the QR code'),
            onTap: () async {
              await Api.forget();
              if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
              widget.onDisconnect();
            },
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}
