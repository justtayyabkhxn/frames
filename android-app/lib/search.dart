import 'package:flutter/material.dart';

import 'actions.dart';
import 'api.dart';
import 'collections.dart';
import 'people.dart';
import 'search_jump.dart';
import 'timeline.dart';
import 'widgets.dart';

const _monthsShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _d(DateTime d) => '${d.day} ${_monthsShort[d.month - 1]} ${d.year}';

/// Dates taken are wall-clock times kept as UTC, so a picked day starts at that day's UTC midnight.
String _day(DateTime d, [int plus = 0]) => DateTime.utc(d.year, d.month, d.day + plus).toIso8601String();

/// A search body as timeline query params.
String _query(Map<String, Object> body) => [
  for (final MapEntry(:key, :value) in body.entries)
    for (final v in value is List ? value : [value]) '$key=${Uri.encodeQueryComponent('$v')}',
].join('&');

/// Search filters, sent with smart search, or as a timeline query without it.
class _Filters {
  String? type; // IMAGE or VIDEO
  bool favorites = false;
  DateTimeRange? range;
  String? city;
  String? make;
  String? lens;
  int? rating;
  bool? inAlbum; // true: in an album, false: in none
  final people = <Map>[];
  final tags = <Map>[];

  bool get any =>
      type != null ||
      favorites ||
      range != null ||
      city != null ||
      make != null ||
      lens != null ||
      rating != null ||
      inAlbum != null ||
      people.isNotEmpty ||
      tags.isNotEmpty;

  void clear() {
    type = city = make = lens = null;
    favorites = false;
    range = null;
    rating = null;
    inAlbum = null;
    people.clear();
    tags.clear();
  }

  Map<String, Object> body() => {
    'type': ?type,
    if (favorites) 'isFavorite': true,
    if (range != null) 'takenAfter': _day(range!.start),
    if (range != null) 'takenBefore': _day(range!.end, 1),
    'city': ?city,
    'make': ?make,
    'lensModel': ?lens,
    'rating': ?rating,
    if (inAlbum == true) 'isInAlbum': true,
    if (inAlbum == false) 'isNotInAlbum': true,
    if (people.isNotEmpty) 'personIds': [for (final p in people) p['id']],
    if (tags.isNotEmpty) 'tagIds': [for (final t in tags) t['id']],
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

  /// Search text matches descriptions instead of what's in the photo.
  var _describe = false;
  Jumps? _jumps;
  Map? _facets;
  final _suggest = Future.wait([
    Api.current!.get('/people?size=40').catchError((_) => {'people': []}),
    Api.current!.get('/search/cities').catchError((_) => []),
  ]);

  /// Counts searches: the answer to one that was overtaken by a newer search is dropped.
  var _seq = 0;

  Future<void> _search() async {
    final q = _text.text.trim();
    final seq = ++_seq;
    if (q.isEmpty && !_f.any) {
      return setState(() {
        _results = _facets = null;
        _jumps = null;
        _busy = false;
      });
    }
    setState(() {
      _busy = true;
      _error = null;
      _facets = null;
      if (q.isEmpty) _jumps = null;
    });
    final api = Api.current!;
    if (q.isNotEmpty) {
      Jumps.find(q).then((j) {
        if (mounted && _text.text.trim() == q) setState(() => _jumps = j);
      });
    }
    try {
      Timeline? t;
      if (q.isNotEmpty && !_describe) {
        try {
          final res = await api.post('/search/smart', {..._f.body(), 'query': q, 'size': 250});
          // Best match first would put nearly every photo under its own date header: show them by date instead
          final items = [for (final a in res['assets']['items']) Asset.fromJson(a)];
          t = Timeline.fixed(items..sort((a, b) => b.date.compareTo(a.date)));
          api
              .post('/search/smart/facets', {..._f.body(), 'query': q})
              .then((f) {
                if (mounted && seq == _seq) setState(() => _facets = f as Map);
              })
              .catchError((_) {});
        } on ApiError {
          // No AI on the PC: search file names instead
        }
      }
      // Filters, descriptions and file names: every match, loaded a month at a time like Photos
      t ??= Timeline(
        '${_query({..._f.body(), if (q.isNotEmpty) (_describe ? 'description' : 'originalFileName'): q})}&order=desc',
      );
      await t.init();
      if (t.error case final e?) throw ApiError(e);
      if (mounted && seq == _seq) setState(() => _results = t);
    } catch (e) {
      if (mounted && seq == _seq) setState(() => _error = '$e');
    } finally {
      if (mounted && seq == _seq) setState(() => _busy = false);
    }
  }

  void _changed(VoidCallback f) {
    setState(f);
    _search();
  }

  Future<String?> _pickValue(String title, String type) async {
    try {
      final values = (await Api.current!.get('/search/suggestions?type=$type') as List).map((v) => '$v').toList();
      return await _pick(title, values, (v) => v);
    } catch (e) {
      if (mounted) snack(context, '$e');
      return null;
    }
  }

  Future<T?> _pick<T>(String title, List<T> values, String Function(T) label) async {
    if (!mounted) return null;
    if (values.isEmpty) {
      snack(context, 'Nothing to choose from yet');
      return null;
    }
    return showModalBottomSheet<T>(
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
              child: Text(title, style: Theme.of(context).textTheme.titleLarge),
            ),
            for (final v in values) ListTile(title: Text(label(v)), onTap: () => Navigator.pop(context, v)),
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
          icon: _f.favorites ? Icons.favorite : Icons.favorite_border,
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
        _chip(
          label: _f.lens ?? 'Any lens',
          icon: Icons.camera_outlined,
          on: _f.lens != null,
          onTap: () async {
            if (_f.lens != null) return _changed(() => _f.lens = null);
            final v = await _pickValue('Lens', 'camera-lens-model');
            if (v != null) _changed(() => _f.lens = v);
          },
        ),
        _chip(
          label: _f.rating == null ? 'Any rating' : '${'★' * _f.rating!} or more',
          icon: Icons.star_half,
          on: _f.rating != null,
          onTap: () async {
            if (_f.rating != null) return _changed(() => _f.rating = null);
            final v = await _pick('Rating', [1, 2, 3, 4, 5], (n) => '${'★' * n}${n < 5 ? ' or more' : ''}');
            if (v != null) _changed(() => _f.rating = v);
          },
        ),
        _chip(
          label: switch (_f.inAlbum) {
            true => 'In an album',
            false => 'Not in any album',
            null => 'Albums',
          },
          icon: Icons.photo_album_outlined,
          on: _f.inAlbum != null,
          onTap: () => _changed(
            () => _f.inAlbum = switch (_f.inAlbum) {
              null => true,
              true => false,
              false => null,
            },
          ),
        ),
        for (final t in _f.tags)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InputChip(
              avatar: const Icon(Icons.sell_outlined, size: 18),
              label: Text('${t['value']}'),
              onDeleted: () => _changed(() => _f.tags.remove(t)),
            ),
          ),
        _chip(
          label: 'Tag',
          icon: Icons.sell_outlined,
          on: false,
          onTap: () async {
            final List<Map> all;
            try {
              all = [
                for (final t in await Api.current!.get('/tags') as List)
                  if (!_f.tags.any((x) => x['id'] == t['id'])) t as Map,
              ]..sort((a, b) => '${a['value']}'.compareTo('${b['value']}'));
            } catch (e) {
              if (mounted) snack(context, '$e');
              return;
            }
            final t = await _pick('Tag', all, (t) => '${t['value']}');
            if (t != null) _changed(() => _f.tags.add(t));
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
            hintText: _describe ? 'Search descriptions' : 'Search your photos',
            leading: const Icon(Icons.search),
            trailing: [
              if (_text.text.isNotEmpty || _f.any)
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'Clear',
                  onPressed: () {
                    _text.clear();
                    _f.clear();
                    _search();
                  },
                ),
              IconButton(
                icon: Icon(_describe ? Icons.notes : Icons.image_search),
                tooltip: _describe ? 'Searching descriptions' : 'Search descriptions instead',
                isSelected: _describe,
                onPressed: () {
                  setState(() => _describe = !_describe);
                  snack(context, _describe ? 'Searching descriptions' : "Searching what's in the photos");
                  if (_text.text.trim().isNotEmpty) _search();
                },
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
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        if (_jumps case final j? when !j.isEmpty) JumpRow(jumps: j),
        if (_facets case final f?)
          FacetRow(
            facets: f,
            onYear: (y) => _changed(() => _f.range = DateTimeRange(start: DateTime(y), end: DateTime(y, 12, 31))),
            onPerson: (p) => _changed(() {
              if (!_f.people.any((x) => x['id'] == p['id'])) _f.people.add(p);
            }),
            onCity: (c) => _changed(() => _f.city = c),
            onTag: (t) => _changed(() {
              if (!_f.tags.any((x) => x['id'] == t['id'])) _f.tags.add(t);
            }),
          ),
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
                : results.total == 0
                ? EmptyState(
                    key: const ValueKey('none'),
                    icon: Icons.search_off,
                    title: 'No matches',
                    message: _f.any
                        ? 'Try fewer filters, or different words.'
                        : 'Try different words, or search descriptions instead.',
                    action: _f.any ? 'Clear filters' : null,
                    onAction: () => _changed(_f.clear),
                  )
                : MediaQuery.removePadding(
                    key: ObjectKey(results),
                    context: context,
                    removeTop: true,
                    child: TimelineView(timeline: results, title: Text('${results.total} results')),
                  ),
          ),
        ),
      ],
    );
  }
}
