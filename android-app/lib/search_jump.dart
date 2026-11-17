import 'package:flutter/material.dart';

import 'api.dart';
import 'collections.dart';
import 'people.dart';

/// Albums, people and places whose name matches the search text.
class Jumps {
  const Jumps(this.albums, this.people, this.places);
  final List albums, people, places;
  bool get isEmpty => albums.isEmpty && people.isEmpty && places.isEmpty;

  static Future<List>? _albumNames;

  static Future<Jumps> find(String text) async {
    final api = Api.current!;
    final q = text.toLowerCase();
    final enc = Uri.encodeQueryComponent(text);
    final r = await Future.wait([
      (_albumNames ??= api.get('/albums/names').then((v) => v as List)).catchError((_) {
        _albumNames = null;
        return [];
      }),
      api.get('/search/person?name=$enc').catchError((_) => []),
      api.get('/search/places?name=$enc').catchError((_) => []),
    ]);
    return Jumps(
      [
        for (final a in r[0] as List)
          if ('${a['albumName']}'.toLowerCase().contains(q)) a,
      ],
      [
        for (final p in r[1] as List)
          if (personName(p) != null) p,
      ],
      (r[2] as List).take(5).toList(),
    );
  }
}

class JumpRow extends StatelessWidget {
  const JumpRow({super.key, required this.jumps});
  final Jumps jumps;

  void _openPlace(BuildContext context, Map p) {
    const d = 0.08;
    final lat = (p['latitude'] as num).toDouble(), lon = (p['longitude'] as num).toDouble();
    openCollection(
      context,
      '${p['name']}',
      'withCoordinates=true&visibility=timeline&order=desc&bbox=${lon - d},${lat - d},${lon + d},${lat + d}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final api = Api.current!;
    Widget chip(Widget avatar, String label, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ActionChip(avatar: avatar, label: Text(label), onPressed: onTap),
    );
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          for (final p in jumps.people)
            chip(
              CircleAvatar(backgroundImage: NetworkImage(api.person(p['id']), headers: api.headers)),
              personName(p)!,
              () => openPerson(context, p),
            ),
          for (final a in jumps.albums)
            chip(
              a['albumThumbnailAssetId'] == null
                  ? const Icon(Icons.photo_album_outlined)
                  : CircleAvatar(
                      backgroundImage: NetworkImage(api.thumb(a['albumThumbnailAssetId']), headers: api.headers),
                    ),
              '${a['albumName']}',
              () => openAlbum(context, a),
            ),
          for (final p in jumps.places)
            chip(const Icon(Icons.place_outlined), '${p['name']}', () => _openPlace(context, p)),
        ],
      ),
    );
  }
}

/// Chips over smart-search results: years with counts, then people, places and tags found in them.
class FacetRow extends StatelessWidget {
  const FacetRow({
    super.key,
    required this.facets,
    required this.onYear,
    required this.onPerson,
    required this.onCity,
    required this.onTag,
  });
  final Map facets;
  final ValueChanged<int> onYear;
  final ValueChanged<Map> onPerson, onTag;
  final ValueChanged<String> onCity;

  @override
  Widget build(BuildContext context) {
    final years = <int, int>{};
    for (final b in facets['timeBuckets'] as List? ?? const []) {
      final y = int.parse('${b['timeBucket']}'.substring(0, 4));
      years[y] = (years[y] ?? 0) + (b['count'] as num).toInt();
    }
    Widget chip(String label, VoidCallback onTap, [IconData? icon]) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ActionChip(avatar: icon == null ? null : Icon(icon, size: 18), label: Text(label), onPressed: onTap),
    );
    final people = facets['people'] as List? ?? const [];
    final cities = facets['cities'] as List? ?? const [];
    final tags = facets['tags'] as List? ?? const [];
    if (years.length < 2 && people.isEmpty && cities.length < 2 && tags.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          if (years.length > 1)
            for (final e in years.entries) chip('${e.key} · ${e.value}', () => onYear(e.key), Icons.event_outlined),
          for (final p in people.take(8)) chip('${p['name']}', () => onPerson(p), Icons.person_outline),
          if (cities.length > 1)
            for (final c in cities.take(8)) chip('$c', () => onCity('$c'), Icons.place_outlined),
          for (final t in tags.take(8)) chip('${t['value']}', () => onTag(t), Icons.sell_outlined),
        ],
      ),
    );
  }
}
