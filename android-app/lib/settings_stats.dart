import 'dart:math';

import 'package:flutter/material.dart';

import 'api.dart';
import 'motion.dart';
import 'settings.dart';

/// Photos, videos and space on the PC, plus a year of activity as a calendar heatmap.
class StatsPage extends StatelessWidget {
  const StatsPage({super.key});

  static Future<(Map, Map<DateTime, int>)> _load() async {
    final api = Api.current!;
    final now = DateTime.now();
    final from = DateTime(now.year - 1, now.month, now.day).toIso8601String().substring(0, 10);
    final r = await Future.wait([api.get('/server/statistics'), api.get('/users/me/calendar-heatmap?from=$from')]);
    final days = {
      for (final d in (r[1] as Map)['series'] as List)
        DateTime.parse('${d['date']}T00:00:00Z'): (d['count'] as num).toInt(),
    };
    return (r[0] as Map, days);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Usage')),
    body: FadeFutureBuilder(
      future: _load(),
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Text('${snap.error}'));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final (s, days) = snap.data!;
        final total = days.values.fold(0, (a, b) => a + b);
        final busiest = days.entries.fold<MapEntry<DateTime, int>?>(
          null,
          (b, e) => b == null || e.value > b.value ? e : b,
        );
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                _Stat(Icons.photo_outlined, 'Photos', '${s['photos']}', formatBytes(s['usagePhotos'] ?? 0)),
                const SizedBox(width: 12),
                _Stat(Icons.videocam_outlined, 'Videos', '${s['videos']}', formatBytes(s['usageVideos'] ?? 0)),
              ],
            ),
            const SizedBox(height: 12),
            Card.filled(
              child: ListTile(
                leading: const Icon(Icons.storage_outlined),
                title: Text(formatBytes(s['usage'] ?? 0)),
                subtitle: const Text('Used by your library on the PC'),
              ),
            ),
            const SizedBox(height: 24),
            Text('Last 12 months', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              '$total photos and videos'
              '${busiest == null ? '' : ' · busiest day ${busiest.key.day}/${busiest.key.month}/${busiest.key.year} (${busiest.value})'}',
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            _Heatmap(days: days),
          ],
        );
      },
    ),
  );
}

class _Stat extends StatelessWidget {
  const _Stat(this.icon, this.label, this.value, this.size);
  final IconData icon;
  final String label, value, size;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Card.filled(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon),
            const SizedBox(height: 8),
            Text(value, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontVariations: semibold)),
            Text('$label · $size'),
          ],
        ),
      ),
    ),
  );
}

/// A week per column, newest on the right; darker means more photos that day.
class _Heatmap extends StatelessWidget {
  const _Heatmap({required this.days});
  final Map<DateTime, int> days;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);
    final start = today.subtract(Duration(days: 52 * 7 + today.weekday - 1));
    final most = days.values.fold(1, max);
    const cell = 13.0, gap = 3.0;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      reverse: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var w = 0; w < 53; w++)
            Padding(
              padding: const EdgeInsets.only(right: gap),
              child: Column(
                children: [
                  for (var d = 0; d < 7; d++)
                    Builder(
                      builder: (context) {
                        final day = start.add(Duration(days: w * 7 + d));
                        if (day.isAfter(today)) return const SizedBox(width: cell, height: cell + gap);
                        final n = days[day] ?? 0;
                        return Tooltip(
                          message: '${day.day}/${day.month}/${day.year}: $n',
                          child: Container(
                            width: cell,
                            height: cell,
                            margin: const EdgeInsets.only(bottom: gap),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(3),
                              color: n == 0
                                  ? scheme.surfaceContainerHighest
                                  : Color.lerp(scheme.primaryContainer, scheme.primary, sqrt(n / most)),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
