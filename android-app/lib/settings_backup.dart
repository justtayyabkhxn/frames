import 'dart:async';

import 'package:flutter/material.dart';

import 'actions.dart';
import 'api.dart';
import 'motion.dart';
import 'settings.dart';

/// Backups of what Frames knows beyond the files (favourites, albums, tags, people...), kept on the PC.
class BackupPage extends StatefulWidget {
  const BackupPage({super.key});
  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  late Future<List> _list = _load();
  var _busy = false;
  Api get api => Api.current!;

  Future<List> _load() async => await api.get('/frames/exports') as List;

  Future<void> _run(String working, Future<String> Function() fn) async {
    setState(() => _busy = true);
    snack(context, working);
    try {
      final done = await fn();
      if (mounted) snack(context, done);
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _list = _load();
      });
    }
  }

  Future<bool> _confirm(String title, String body, String ok) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(ok)),
          ],
        ),
      ) ??
      false;

  static String _when(String iso) {
    final d = DateTime.parse(iso).toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.day}/${d.month}/${d.year}, ${two(d.hour)}:${two(d.minute)}';
  }

  Future<void> _restore(Map e) async {
    if (!await _confirm(
      'Restore this backup?',
      'Favourites, archive marks, albums, tags, people and faces, ratings, descriptions, locations and settings '
          'from ${_when(e['createdAt'])} are put back into your library. What you changed since may be overwritten. '
          'This can\'t be undone.',
      'Restore',
    )) {
      return;
    }
    await _run('Restoring…', () async {
      final r = await api.post('/frames/import?name=${Uri.encodeQueryComponent(e['name'])}', {}) as Map;
      return 'Restored ${r['files']} files, ${r['albums']} albums, ${r['people']} people'
          '${(r['missing'] ?? 0) > 0 ? ' (${r['missing']} files not found)' : ''}';
    });
  }

  Future<void> _delete(Map e) async {
    if (!await _confirm('Delete this backup?', 'The backup file is removed from your PC.', 'Delete')) return;
    await _run('Deleting…', () async {
      await api.delete('/frames/exports/${Uri.encodeComponent(e['name'])}', {});
      return 'Backup deleted';
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Backup and restore')),
    floatingActionButton: FloatingActionButton.extended(
      icon: const Icon(Icons.backup_outlined),
      label: const Text('Back up now'),
      onPressed: _busy
          ? null
          : () => _run('Backing up…', () async {
              final c = ((await api.post('/frames/export', {})) as Map)['counts'] as Map;
              return 'Backed up ${c['files']} files, ${c['albums']} albums, ${c['people']} people';
            }),
    ),
    body: FadeFutureBuilder(
      future: _list,
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Text('${snap.error}'));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final list = snap.data!;
        return ListView(
          padding: const EdgeInsets.only(bottom: 96),
          children: [
            if (_busy) const LinearProgressIndicator(),
            const ListTile(
              leading: Icon(Icons.info_outline),
              subtitle: Text(
                'A backup holds what Frames knows beyond the photos themselves: favourites, archive, albums, tags, '
                'people and faces, ratings, descriptions, locations and settings. It is saved in Frames\' data '
                'folder on your PC.',
              ),
            ),
            if (list.isEmpty) const ListTile(title: Text('No backups yet')),
            for (final e in list)
              ListTile(
                leading: const Icon(Icons.history),
                title: Text(_when(e['createdAt'])),
                subtitle: Text(formatBytes(e['size'] ?? 0)),
                trailing: PopupMenuButton<String>(
                  enabled: !_busy,
                  onSelected: (v) => v == 'restore' ? _restore(e) : _delete(e),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'restore', child: Text('Restore')),
                    PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
              ),
          ],
        );
      },
    ),
  );
}
