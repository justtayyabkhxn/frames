import 'dart:async';

import 'package:flutter/material.dart';

import 'actions.dart';
import 'api.dart';
import 'settings.dart';

/// What the PC is working on: indexing files and the AI engine (smart search, faces), refreshed every few seconds.
class JobsPage extends StatefulWidget {
  const JobsPage({super.key});
  @override
  State<JobsPage> createState() => _JobsPageState();
}

const _queues = {
  'library': ('Indexing', 'Reads new and changed files on the PC', Icons.photo_library_outlined),
  'smartSearch': ('Smart search', 'AI descriptions for searching by what is in a photo', Icons.manage_search),
  'faceDetection': ('Faces', 'Finds faces and groups them into people', Icons.face_outlined),
};

class _JobsPageState extends State<JobsPage> {
  Map<String, Map> _stats = {};
  Object? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final list = await Api.current!.get('/queues') as List;
      if (mounted) setState(() => _stats = {for (final q in list) q['name'] as String: q['statistics'] as Map});
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_error != null && _stats.isEmpty) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text('$_error')),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Library jobs')),
      body: _stats.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                for (final MapEntry(key: name, value: (title, about, icon)) in _queues.entries)
                  if (_stats[name] case final s?)
                    Card.filled(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          children: [
                            ListTile(
                              leading: Icon(icon),
                              title: Text(title),
                              subtitle: Text(about),
                              trailing: (s['active'] ?? 0) > 0
                                  ? const SizedBox.square(
                                      dimension: 20,
                                      child: CircularProgressIndicator(strokeWidth: 2.5),
                                    )
                                  : Icon(Icons.check_circle_outline, color: scheme.primary),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(72, 0, 16, 8),
                              child: Row(
                                children: [
                                  _count('Done', s['completed']),
                                  _count('Waiting', s['waiting']),
                                  _count('Failed', s['failed'], scheme.error),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: FilledButton.tonalIcon(
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Run all now'),
                    onPressed: () async {
                      try {
                        await Api.current!.put('/jobs/library', {'command': 'start'});
                        await IndexStatus.instance.refresh();
                        await _refresh();
                        if (context.mounted) snack(context, 'Frames is checking your library');
                      } catch (e) {
                        if (context.mounted) snack(context, '$e');
                      }
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    'Frames scans the library and then feeds new photos to the AI engine, so one run covers every job.',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _count(String label, Object? n, [Color? color]) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${n ?? 0}',
          style: TextStyle(fontSize: 18, fontVariations: medium, color: (n ?? 0) == 0 ? null : color),
        ),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    ),
  );
}
