import 'package:flutter/material.dart';

import 'actions.dart';
import 'api.dart';
import 'collections.dart';
import 'timeline.dart';

const _monthsShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _d(DateTime d) => '${d.day} ${_monthsShort[d.month - 1]} ${d.year}';

/// Search filters, sent with both smart search and metadata search.
class _Filters {
  String? type; // IMAGE or VIDEO
  bool favorites = false;
  DateTimeRange? range;
  String? city;
  String? make;
  final people = <Map>[];

  bool get any => type != null || favorites || range != null || city != null || make != null || people.isNotEmpty;

  Map<String, Object> body() => {
    'type': ?type,
    if (favorites) 'isFavorite': true,
    if (range != null) 'takenAfter': range!.start.toIso8601String(),
    if (range != null) 'takenBefore': range!.end.add(const Duration(days: 1)).toIso8601String(),
    'city': ?city,
    'make': ?make,
    if (people.isNotEmpty) 'personIds': [for (final p in people) p['id']],
  };
}

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _text = TextEditingController();
  final _f = _Filters();
  Timeline? _results;
  var _busy = false;
  String? _error;
  final _suggest = Future.wait([
    Api.current!.get('/people?size=40').catchError((_) => {'people': []}),
    Api.current!.get('/search/cities').catchError((_) => []),
  ]);

  Future<void> _search() async {
    final q = _text.text.trim();
    if (q.isEmpty && !_f.any) return setState(() => _results = null);
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = Api.current!;
    try {
      dynamic res;
      if (q.isEmpty) {
        res = await api.post('/search/metadata', {..._f.body(), 'size': 500});
      } else {
        try {
          res = await api.post('/search/smart', {..._f.body(), 'query': q, 'size': 250});
        } on ApiError {
          // No AI on the PC: search file names instead
          res = await api.post('/search/metadata', {..._f.body(), 'originalFileName': q, 'size': 500});
        }
      }
      final items = [for (final a in res['assets']['items']) Asset.fromJson(a)];
      setState(() => _results = Timeline.fixed(items));
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _changed(VoidCallback f) {
    setState(f);
    _search();
  }

  Future<String?> _pickValue(String title, String type) async {
    final values = (await Api.current!.get('/search/suggestions?type=$type') as List).map((v) => '$v').toList();
    if (!mounted) return null;
    if (values.isEmpty) {
      snack(context, 'Nothing to choose from yet');
      return null;
    }
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        builder: (context, scroll) => ListView(
          controller: scroll,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(title, style: Theme.of(context).textTheme.titleMedium),
            ),
            for (final v in values) ListTile(title: Text(v), onTap: () => Navigator.pop(context, v)),
          ],
        ),
      ),
    );
  }

  Widget _chip({required String label, required bool on, required VoidCallback onTap, IconData? icon}) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: FilterChip(
      avatar: icon == null ? null : Icon(icon, size: 18),
      label: Text(label),
      selected: on,
      showCheckmark: false,
      onSelected: (_) => onTap(),
    ),
  );

  Widget _filterBar() => SizedBox(
    height: 48,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        _chip(
          label: _f.type == 'VIDEO' ? 'Videos' : (_f.type == 'IMAGE' ? 'Photos' : 'Photos & videos'),
          icon: _f.type == 'VIDEO' ? Icons.videocam_outlined : Icons.photo_outlined,
          on: _f.type != null,
          onTap: () => _changed(
            () => _f.type = switch (_f.type) {
              null => 'IMAGE',
              'IMAGE' => 'VIDEO',
              _ => null,
            },
          ),
        ),
        _chip(
          label: 'Favourites',
          icon: Icons.star_border,
          on: _f.favorites,
          onTap: () => _changed(() => _f.favorites = !_f.favorites),
        ),
        _chip(
          label: _f.range == null ? 'Any date' : '${_d(_f.range!.start)} – ${_d(_f.range!.end)}',
          icon: Icons.date_range_outlined,
          on: _f.range != null,
          onTap: () async {
            if (_f.range != null) return _changed(() => _f.range = null);
            final r = await showDateRangePicker(
              context: context,
              firstDate: DateTime(1900),
              lastDate: DateTime.now(),
              initialEntryMode: DatePickerEntryMode.calendarOnly,
            );
            if (r != null) _changed(() => _f.range = r);
          },
        ),
        _chip(
          label: _f.city ?? 'Any place',
          icon: Icons.place_outlined,
          on: _f.city != null,
          onTap: () async {
            if (_f.city != null) return _changed(() => _f.city = null);
            final v = await _pickValue('Place', 'city');
            if (v != null) _changed(() => _f.city = v);
          },
        ),
        _chip(
          label: _f.make ?? 'Any camera',
          icon: Icons.camera_alt_outlined,
          on: _f.make != null,
          onTap: () async {
            if (_f.make != null) return _changed(() => _f.make = null);
            final v = await _pickValue('Camera', 'camera-make');
            if (v != null) _changed(() => _f.make = v);
          },
        ),
        for (final p in _f.people)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InputChip(
              avatar: CircleAvatar(
                backgroundImage: NetworkImage(Api.current!.person(p['id']), headers: Api.current!.headers),
              ),
              label: Text((p['name'] as String?)?.isNotEmpty == true ? p['name'] : 'Someone'),
              onDeleted: () => _changed(() => _f.people.remove(p)),
            ),
          ),
        _chip(
          label: 'Person',
          icon: Icons.person_add_alt_outlined,
          on: false,
          onTap: () async {
            final p = await pickPerson(context, 'Photos with…');
            if (p != null) _changed(() => _f.people.add(p));
          },
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final results = _results;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 8, 16, 4),
          child: SearchBar(
            controller: _text,
            hintText: 'Search your photos',
            leading: const Icon(Icons.search),
            trailing: [
              if (_text.text.isNotEmpty || _f.any)
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'Clear',
                  onPressed: () => setState(() {
                    _text.clear();
                    _f
                      ..type = null
                      ..favorites = false
                      ..range = null
                      ..city = null
                      ..make = null
                      ..people.clear();
                    _results = null;
                  }),
                ),
            ],
            elevation: const WidgetStatePropertyAll(0),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _search(),
            textInputAction: TextInputAction.search,
          ),
        ),
        _filterBar(),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          child: _busy ? const LinearProgressIndicator() : const SizedBox(width: double.infinity),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!)),
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: results == null
                ? FutureBuilder(
                    key: const ValueKey('suggest'),
                    future: _suggest,
                    builder: (context, snap) => ListView(
                      padding: EdgeInsets.zero,
                      children: [
                        if (snap.data case [final Map people, final List places]) ...[
                          PeopleRow(people: people['people'] as List),
                          PlacesRow(places: places),
                        ],
                        const Section('Try'),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final s in ['Beach', 'Birthday cake', 'Dogs', 'Sunset', 'Mountains', 'Food'])
                                ActionChip(
                                  label: Text(s),
                                  onPressed: () {
                                    _text.text = s;
                                    _search();
                                  },
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                : results.loaded.isEmpty
                ? const Center(key: ValueKey('none'), child: Text('No matches'))
                : MediaQuery.removePadding(
                    key: ObjectKey(results),
                    context: context,
                    removeTop: true,
                    child: TimelineView(timeline: results, title: Text('${results.loaded.length} results')),
                  ),
          ),
        ),
      ],
    );
  }
}
