import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import 'actions.dart';
import 'api.dart';
import 'edit.dart';
import 'timeline.dart';
import 'viewer.dart';

class _Day {
  _Day(this.date, this.missing, this.nearby);
  final DateTime date;
  final List<Asset> missing;

  /// Where another photo from the same day was taken.
  final LatLng? nearby;
  final picked = <String>{};
}

/// Days with photos that have no location, newest first; give a whole day (or some of its photos) a place.
class AddLocationsPage extends StatefulWidget {
  const AddLocationsPage({super.key});
  @override
  State<AddLocationsPage> createState() => _AddLocationsPageState();
}

class _AddLocationsPageState extends State<AddLocationsPage> {
  static const _query = 'visibility=timeline&order=desc';
  final _days = <_Day>[];
  List<String>? _months;
  var _next = 0;
  var _loading = false;
  Object? _error;
  Api get api => Api.current!;

  @override
  void initState() {
    super.initState();
    _more();
  }

  /// Loads months until a few more days turn up (or the library ends).
  Future<void> _more() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _months ??= [
        for (final b in await api.get('/timeline/buckets?$_query') as List) '${b['timeBucket']}'.substring(0, 10),
      ];
      final want = _days.length + 8;
      while (_days.length < want && _next < _months!.length) {
        final c = await api.get('/timeline/bucket?$_query&timeBucket=${_months![_next]}') as Map<String, dynamic>;
        _next++;
        final assets = Asset.fromColumns(c);
        final lat = c['latitude'] as List?, lon = c['longitude'] as List?;
        final byDay = <DateTime, List<int>>{};
        for (final (i, a) in assets.indexed) {
          byDay.putIfAbsent(DateTime.utc(a.date.year, a.date.month, a.date.day), () => []).add(i);
        }
        for (final MapEntry(key: day, value: idx) in byDay.entries) {
          bool has(int i) => lat?[i] != null && lon?[i] != null;
          final missing = [
            for (final i in idx)
              if (!has(i)) assets[i],
          ];
          if (missing.isEmpty) continue;
          final g = idx.where(has).firstOrNull;
          _days.add(
            _Day(day, missing, g == null ? null : LatLng((lat![g] as num).toDouble(), (lon![g] as num).toDouble())),
          );
        }
      }
    } catch (e) {
      _error = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _apply(_Day d, {LatLng? at}) async {
    final chosen = d.picked.isEmpty ? d.missing : d.missing.where((a) => d.picked.contains(a.id)).toList();
    try {
      if (at != null) {
        await updateAssets(chosen, {'latitude': at.latitude, 'longitude': at.longitude});
      } else if (!await editLocations(context, chosen, at: d.nearby)) {
        return;
      }
      setState(() {
        d.missing.removeWhere(chosen.contains);
        d.picked.clear();
        if (d.missing.isEmpty) _days.remove(d);
      });
      if (mounted) snack(context, 'Location set for ${chosen.length == 1 ? '1 item' : '${chosen.length} items'}');
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = _months != null && _next >= _months!.length;
    return Scaffold(
      appBar: AppBar(title: const Text('Add locations')),
      body: _error != null && _days.isEmpty
          ? Center(child: Text('$_error'))
          : _days.isEmpty && done
          ? const Center(child: Text('Every photo has a location'))
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 24),
              itemCount: _days.length + 1,
              itemBuilder: (context, i) {
                if (i < _days.length) return _card(_days[i]);
                // A month that failed to load is retried on a tap, not skipped
                if (_error != null) {
                  return TextButton(
                    onPressed: _more,
                    child: Text('$_error\nTap to try again', textAlign: TextAlign.center),
                  );
                }
                if (!done && !_loading) WidgetsBinding.instance.addPostFrameCallback((_) => _more());
                return done
                    ? const SizedBox.shrink()
                    : const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      );
              },
            ),
    );
  }

  Widget _card(_Day d) {
    final api = this.api;
    final scheme = Theme.of(context).colorScheme;
    final n = d.picked.isEmpty ? d.missing.length : d.picked.length;
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${dayTitle(d.date)}${d.date.year == DateTime.now().year ? ', ${d.date.year}' : ''}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Text(
              '${d.missing.length} without a location${d.picked.isEmpty ? '' : ' · ${d.picked.length} selected'}',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 84,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: d.missing.length,
                separatorBuilder: (_, _) => const SizedBox(width: 4),
                itemBuilder: (context, k) {
                  final a = d.missing[k];
                  final on = d.picked.contains(a.id);
                  return GestureDetector(
                    onTap: () => setState(() => on ? d.picked.remove(a.id) : d.picked.add(a.id)),
                    onLongPress: () => Navigator.of(context).push(viewerRoute(Timeline.fixed(d.missing), a.id)),
                    child: Stack(
                      children: [
                        AnimatedPadding(
                          duration: const Duration(milliseconds: 150),
                          padding: EdgeInsets.all(on ? 6 : 0),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.network(
                              api.thumb(a.id),
                              headers: api.headers,
                              width: on ? 72 : 84,
                              height: on ? 72 : 84,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                        if (on) Icon(Icons.check_circle, color: scheme.primary),
                      ],
                    ),
                  );
                },
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (d.nearby != null)
                  TextButton(
                    onPressed: () => _apply(d, at: d.nearby),
                    child: const Text("Use this day's place"),
                  ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.edit_location_alt_outlined),
                  label: Text(n == d.missing.length ? 'Set for all $n' : 'Set for $n'),
                  onPressed: () => _apply(d),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
