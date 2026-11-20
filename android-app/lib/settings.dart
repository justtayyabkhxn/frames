import 'dart:async';

import 'package:flutter/material.dart';

import 'actions.dart';
import 'api.dart';
import 'settings_backup.dart';
import 'settings_faces.dart';
import 'settings_jobs.dart';
import 'settings_stats.dart';
import 'timeline.dart';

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

/// Calls `fn` every few seconds, skipping the calls while the app is in the background.
Timer poll(VoidCallback fn) => Timer.periodic(const Duration(seconds: 3), (_) {
  final s = WidgetsBinding.instance.lifecycleState;
  if (s == null || s == AppLifecycleState.resumed || s == AppLifecycleState.inactive) fn();
});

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
      final was = busy;
      value = await Api.current!.get('/frames/status') as Map<String, dynamic>;
      // A scan just finished: Photos shows what it found
      if (was && !busy) Timeline.photos?.refresh();
      notifyListeners();
    } catch (_) {}
  }

  void watch() {
    if (_watchers++ == 0) {
      refresh();
      _timer = poll(refresh);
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
  Map? _prefs;

  @override
  void initState() {
    super.initState();
    s.watch();
    Api.current!.get('/users/me/preferences').then((p) {
      if (mounted) setState(() => _prefs = p as Map);
    }, onError: (_) {});
  }

  /// Preferences stored on the PC, shared with the web app.
  Future<void> _setPref(String group, bool on) async {
    try {
      final p = await Api.current!.put('/users/me/preferences', {
        group: {'enabled': on},
      });
      if (mounted) setState(() => _prefs = p as Map);
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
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
          head('Library'),
          for (final (icon, title, subtitle, page) in [
            (Icons.pie_chart_outline, 'Usage', 'Photos, videos, space and activity', const StatsPage()),
            (Icons.work_history_outlined, 'Library jobs', 'Indexing, smart search and faces', const JobsPage()),
            (Icons.backup_outlined, 'Backup and restore', 'Albums, people, tags and more', const BackupPage()),
            (
              Icons.face_retouching_natural,
              'Face cleanup',
              'Find faces filed under the wrong person',
              const FaceCleanupPage(),
            ),
          ])
            ListTile(
              leading: Icon(icon),
              title: Text(title),
              subtitle: Text(subtitle),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page)),
            ),
          if (_prefs case final p?) ...[
            SwitchListTile(
              secondary: const Icon(Icons.history_toggle_off),
              title: const Text('Make memories'),
              subtitle: const Text('Frames builds "years ago" memories for the web app and this phone'),
              value: p['memories']?['enabled'] != false,
              onChanged: (v) => _setPref('memories', v),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.star_outline_rounded),
              title: const Text('Star ratings'),
              subtitle: const Text('Show ratings in the web app'),
              value: p['ratings']?['enabled'] != false,
              onChanged: (v) => _setPref('ratings', v),
            ),
          ],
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
              title: const Text('Memories on this phone'),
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
                items: [
                  for (final n in const [3, 5, 8, 15]) DropdownMenuItem(value: n, child: Text('${n}s')),
                ],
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
