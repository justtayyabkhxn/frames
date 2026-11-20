import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'actions.dart';
import 'api.dart';
import 'timeline.dart';

/// Metadata edits: the PC writes them into each photo's file (EXIF), so the web app sees them too.
const editActs = [_describe, _date, _location, _tag, _refresh];

List<String> _ids(List<Asset> a) => [for (final x in a) x.id];
String _n(List<Asset> a) => a.length == 1 ? '1 item' : '${a.length} items';

Future<void> updateAssets(List<Asset> a, Map<String, Object?> body) => a.length == 1
    ? Api.current!.put('/assets/${a.first.id}', body)
    : Api.current!.put('/assets', {'ids': _ids(a), ...body});

const _describe = Act('Edit description', Icons.notes, _doDescribe);
Future<void> _doDescribe(BuildContext context, Timeline t, List<Asset> a) async {
  if (await editDescription(context, a) != null && context.mounted) snack(context, 'Description saved');
}

/// Without `current` (a selection, or the viewer's menu) the old text isn't shown, so an empty Save is a cancel.
Future<String?> editDescription(BuildContext context, List<Asset> a, [String? current]) async {
  final d = await askText(context, 'Description', 'Description', current ?? '', true, current != null);
  if (d == null) return null;
  await updateAssets(a, {'description': d});
  return d;
}

const _date = Act('Edit date', Icons.edit_calendar_outlined, _doDate);
Future<void> _doDate(BuildContext context, Timeline t, List<Asset> a) async {
  if (!await editDates(context, a)) return;
  t.touch();
  if (context.mounted) snack(context, 'Date changed for ${_n(a)}');
}

const _zones = [
  '-12:00', '-11:00', '-10:00', '-09:30', '-09:00', '-08:00', '-07:00', '-06:00', '-05:00', '-04:00', //
  '-03:30', '-03:00', '-02:00', '-01:00', '+00:00', '+01:00', '+02:00', '+03:00', '+03:30', '+04:00', //
  '+04:30', '+05:00', '+05:30', '+05:45', '+06:00', '+06:30', '+07:00', '+08:00', '+08:45', '+09:00', //
  '+09:30', '+10:00', '+10:30', '+11:00', '+12:00', '+12:45', '+13:00', '+14:00',
];
String _two(int n) => n.toString().padLeft(2, '0');

/// Date, time and time zone; several photos can also be shifted by the same amount. True when saved.
Future<bool> editDates(BuildContext context, List<Asset> a, {String? timeZone}) async {
  final from = a.first.date;
  var day = from, time = TimeOfDay(hour: from.hour, minute: from.minute);
  var shift = false;
  String? zone = RegExp(r'[+-]\d{2}:\d{2}').firstMatch(timeZone ?? '')?[0];
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, set) => AlertDialog(
        title: Text(a.length == 1 ? 'Date and time' : 'Date of ${_n(a)}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (a.length > 1) ...[
              SegmentedButton(
                segments: const [
                  ButtonSegment(value: false, label: Text('Set')),
                  ButtonSegment(value: true, label: Text('Shift')),
                ],
                selected: {shift},
                onSelectionChanged: (v) => set(() => shift = v.first),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  shift
                      ? 'Pick the right date for the first photo; the others move by the same amount.'
                      : 'All of them get this date and time.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.calendar_today_outlined),
              title: Text('${dayTitle(day)}${day.year == DateTime.now().year ? ', ${day.year}' : ''}'),
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: DateTime(day.year, day.month, day.day),
                  firstDate: DateTime(1800),
                  lastDate: DateTime(2200),
                );
                if (d != null) set(() => day = DateTime.utc(d.year, d.month, d.day));
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule),
              title: Text('${_two(time.hour)}:${_two(time.minute)}'),
              onTap: () async {
                final t = await showTimePicker(context: context, initialTime: time);
                if (t != null) set(() => time = t);
              },
            ),
            if (!shift)
              DropdownButtonFormField<String?>(
                initialValue: zone,
                decoration: const InputDecoration(labelText: 'Time zone', prefixIcon: Icon(Icons.public)),
                items: [
                  const DropdownMenuItem(value: null, child: Text('Unchanged')),
                  for (final z in _zones) DropdownMenuItem(value: z, child: Text('UTC$z')),
                ],
                onChanged: (v) => zone = v,
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
        ],
      ),
    ),
  );
  if (ok != true) return false;
  final to = DateTime.utc(day.year, day.month, day.day, time.hour, time.minute, from.second);
  if (shift) {
    // Each photo gets its new date as a fixed value, all worked out before the first write: retrying after an
    // error, or shifting again while this runs, can't move a photo twice
    final by = to.difference(a.first.date);
    final dates = [for (final x in a) x.date.add(by)];
    for (final (i, x) in a.indexed) {
      await Api.current!.put('/assets/${x.id}', {'dateTimeOriginal': dates[i].toIso8601String().substring(0, 19)});
    }
    for (final (i, x) in a.indexed) {
      x.date = dates[i];
    }
  } else {
    await updateAssets(a, {'dateTimeOriginal': to.toIso8601String().substring(0, 19), 'timeZone': ?zone});
    for (final x in a) {
      x.date = to;
    }
  }
  return true;
}

const _location = Act('Edit location', Icons.edit_location_alt_outlined, _doLocation);
Future<void> _doLocation(BuildContext context, Timeline t, List<Asset> a) async {
  if (await editLocations(context, a) && context.mounted) snack(context, 'Location set for ${_n(a)}');
}

Future<bool> editLocations(BuildContext context, List<Asset> a, {LatLng? at}) async {
  final p = await Navigator.of(context).push<LatLng>(MaterialPageRoute(builder: (_) => LocationPicker(at: at)));
  if (p == null) return false;
  await updateAssets(a, {'latitude': p.latitude, 'longitude': p.longitude});
  return true;
}

/// Move the map under the pin, or search a place by name.
class LocationPicker extends StatefulWidget {
  const LocationPicker({super.key, this.at});
  final LatLng? at;
  @override
  State<LocationPicker> createState() => _LocationPickerState();
}

class _LocationPickerState extends State<LocationPicker> {
  final _map = MapController();
  final _query = TextEditingController();
  var _places = const [];
  Timer? _wait;

  @override
  void dispose() {
    _wait?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _search(String q) {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 300), () async {
      try {
        final list = q.trim().isEmpty
            ? const []
            : await Api.current!.get('/search/places?name=${Uri.encodeQueryComponent(q.trim())}') as List;
        if (mounted) setState(() => _places = list);
      } catch (e) {
        if (mounted) snack(context, '$e');
      }
    });
  }

  void _go(Map p) {
    _map.move(LatLng((p['latitude'] as num).toDouble(), (p['longitude'] as num).toDouble()), 13);
    FocusScope.of(context).unfocus();
    setState(() => _places = const []);
  }

  @override
  Widget build(BuildContext context) {
    final api = Api.current!;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _query,
          decoration: const InputDecoration(hintText: 'Search places', border: InputBorder.none),
          textInputAction: TextInputAction.search,
          onChanged: _search,
          onSubmitted: (_) => _places.isNotEmpty ? _go(_places.first) : null,
        ),
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: widget.at ?? const LatLng(20, 0),
              initialZoom: widget.at == null ? 2 : 14,
              minZoom: 2,
              maxZoom: 19,
              interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
              onTap: (_, p) => _map.move(p, _map.camera.zoom),
            ),
            children: [
              TileLayer(
                urlTemplate: '${api.base}/apps/memories/api/map/tiles/{z}/{x}/{y}.png',
                tileProvider: NetworkTileProvider(headers: api.headers),
                userAgentPackageName: 'dev.frames.app',
              ),
            ],
          ),
          IgnorePointer(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 44),
                child: Icon(Icons.place, size: 48, color: scheme.primary),
              ),
            ),
          ),
          if (_places.isNotEmpty)
            Material(
              elevation: 3,
              color: scheme.surfaceContainer,
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final p in _places)
                    ListTile(
                      leading: const Icon(Icons.place_outlined),
                      title: Text('${p['name']}'),
                      subtitle: Text([p['admin1name'], p['admin2name']].whereType<String>().join(', ')),
                      onTap: () => _go(p),
                    ),
                ],
              ),
            ),
        ],
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.check),
        label: const Text('Use this location'),
        onPressed: () => Navigator.pop(context, _map.camera.center),
      ),
    );
  }
}

const _tag = Act('Add tags', Icons.sell_outlined, _doTag);
Future<void> _doTag(BuildContext context, Timeline t, List<Asset> a) async {
  final n = await addTags(context, a);
  if (n > 0 && context.mounted) snack(context, n == 1 ? 'Tag added' : '$n tags added');
}

/// Pick tags (or type a new one) and add them to the photos. Returns how many tags were added.
Future<int> addTags(BuildContext context, List<Asset> a, {Set<String> have = const {}}) async {
  final all = [for (final t in await Api.current!.get('/tags') as List) '${t['value']}']..sort();
  if (!context.mounted) return 0;
  final picked = <String>{};
  final query = TextEditingController();
  final ok = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: StatefulBuilder(
        builder: (context, set) {
          final q = query.text.trim();
          final shown = [
            for (final t in all)
              if (!have.contains(t) && t.toLowerCase().contains(q.toLowerCase())) t,
          ];
          final fresh = q.isNotEmpty && !all.contains(q) && !picked.contains(q);
          return SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.6,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    controller: query,
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Find or create a tag'),
                    onChanged: (_) => set(() {}),
                  ),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      if (fresh)
                        ListTile(
                          leading: const Icon(Icons.add),
                          title: Text('Create "$q"'),
                          onTap: () => set(() {
                            picked.add(q);
                            all.add(q);
                            query.clear();
                          }),
                        ),
                      for (final t in shown)
                        CheckboxListTile(
                          value: picked.contains(t),
                          title: Text(t),
                          onChanged: (v) => set(() => v! ? picked.add(t) : picked.remove(t)),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: FilledButton(
                    onPressed: picked.isEmpty ? null : () => Navigator.pop(context, true),
                    child: Text(picked.length > 1 ? 'Add ${picked.length} tags' : 'Add tag'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
  query.dispose();
  if (ok != true) return 0;
  final tags = await Api.current!.put('/tags', {'tags': picked.toList()}) as List;
  await Api.current!.put('/tags/assets', {
    'tagIds': [for (final t in tags) t['id']],
    'assetIds': _ids(a),
  });
  return tags.length;
}

const _refresh = Act('Refresh from file', Icons.refresh, _doRefresh);
Future<void> _doRefresh(BuildContext context, Timeline t, List<Asset> a) async {
  await Api.current!.post('/assets/jobs', {'assetIds': _ids(a), 'name': 'refresh-metadata'});
  if (context.mounted) snack(context, '${_n(a)} read again from the file');
}
