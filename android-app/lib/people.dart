import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'actions.dart';
import 'api.dart';
import 'collections.dart';
import 'motion.dart';
import 'timeline.dart';
import 'widgets.dart';

String? personName(Map p) => (p['name'] as String?)?.isNotEmpty == true ? p['name'] as String : null;

/// Favourites first, otherwise in the server's order.
List sortPeople(List people) => [
  ...people.where((p) => p['isFavorite'] == true),
  ...people.where((p) => p['isFavorite'] != true),
];

/// With `hero`, the avatar flies into the person's page title (only one per person on a screen).
Widget personAvatar(Map p, double r, {bool hero = false}) {
  final api = Api.current!;
  Widget face = ClipOval(
    child: SizedBox.square(
      dimension: r * 2,
      child: ColoredBox(
        color: Colors.black12,
        child: NetImage(api.person(p['id']), headers: api.headers),
      ),
    ),
  );
  if (hero) face = Hero(tag: 'person-${p['id']}', child: face);
  if (p['isFavorite'] != true) return face;
  return Stack(
    children: [
      face,
      Positioned(
        right: 0,
        bottom: 0,
        child: Builder(
          builder: (context) {
            final scheme = Theme.of(context).colorScheme;
            return CircleAvatar(
              radius: 11,
              backgroundColor: scheme.surface,
              child: Icon(Icons.favorite, size: 14, color: scheme.primary),
            );
          },
        ),
      ),
    ],
  );
}

/// A new profile picture keeps the same URL: drop the cached one.
void evictAvatar(String id) => NetworkImage(Api.current!.person(id)).evict();

void openPerson(BuildContext context, Map p) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => PersonPage(person: p)));

int _age(DateTime born) {
  final now = DateTime.now();
  return now.year - born.year - (now.month < born.month || (now.month == born.month && now.day < born.day) ? 1 : 0);
}

/// A person's photos. Menu: name, birthday, cover face, merge, hide; star to favourite; face suggestions on top.
class PersonPage extends StatefulWidget {
  const PersonPage({super.key, required this.person});
  final Map person;
  @override
  State<PersonPage> createState() => _PersonPageState();
}

class _PersonPageState extends State<PersonPage> {
  late final _timeline = Timeline('personId=$_id&order=desc', kind: Kind.person);
  late Future<int> _suggestions = _countSuggestions();
  Map get p => widget.person;
  String get _id => p['id'];
  Api get api => Api.current!;

  Future<int> _countSuggestions() async {
    if (personName(p) == null) return 0;
    try {
      return ((await api.get('/people/$_id/face-suggestions?size=1')) as Map)['total'] as int? ?? 0;
    } catch (_) {
      return 0; // No AI engine on the PC
    }
  }

  Future<void> _run(Future<void> Function() fn) async {
    try {
      await fn();
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
  }

  Future<void> _rename() async {
    final n = await askText(context, 'Name this person', 'Name', personName(p) ?? '');
    if (n == null || !mounted) return;
    try {
      await api.put('/people/$_id', {'name': n});
      p['name'] = n;
      if (mounted) snack(context, 'Named $n');
    } on ApiError catch (e) {
      if (!e.message.contains('merge') || !mounted) rethrow;
      await _mergeInto(n);
    }
  }

  /// Someone else already has that name: offer to make them one person.
  Future<void> _mergeInto(String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$name already exists'),
        content: Text('Are they the same person? Merging moves these photos to $name.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Merge')),
        ],
      ),
    );
    if (ok != true) return;
    final found = await api.get('/search/person?name=${Uri.encodeQueryComponent(name)}&withHidden=true') as List;
    final other = found.firstWhere((x) => x['name'] == name && x['id'] != _id, orElse: () => null);
    if (other == null) throw ApiError('Could not find $name');
    await api.post('/people/${other['id']}/merge', {
      'ids': [_id],
    });
    if (!mounted) return;
    Navigator.pop(context);
    snack(context, 'Merged into $name');
  }

  Future<void> _birthday() async {
    final old = DateTime.tryParse('${p['birthDate']}');
    final d = await showDatePicker(
      context: context,
      initialDate: old ?? DateTime(DateTime.now().year - 30),
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      helpText: 'Birthday',
    );
    if (d == null) return;
    final iso = d.toIso8601String().substring(0, 10);
    await api.put('/people/$_id', {'birthDate': iso});
    p['birthDate'] = iso;
  }

  Future<void> _menu(String v) => _run(() async {
    switch (v) {
      case 'name':
        await _rename();
      case 'birthday':
        await _birthday();
      case 'no-birthday':
        await api.put('/people/$_id', {'birthDate': null});
        p['birthDate'] = null;
      case 'cover':
        final face = await Navigator.of(context)
            .push<String>(MaterialPageRoute(builder: (_) => _CoverPicker(person: p)));
        if (face == null) return;
        await api.put('/people/$_id/representative-face', {'assetFaceId': face});
        evictAvatar(_id);
        if (mounted) snack(context, 'Cover face changed');
      case 'merge':
        final other = await pickPerson(context, 'Same person as…', exclude: _id);
        if (other == null || other.isEmpty || !mounted) return;
        if (!await confirm(
          context,
          'Merge ${personName(other) ?? 'this person'} into ${personName(p) ?? 'this person'}?',
          "Their photos move here. This can't be undone.",
          'Merge',
        )) {
          return;
        }
        await api.post('/people/$_id/merge', {
          'ids': [other['id']],
        });
        _timeline.init();
        if (mounted) snack(context, 'Merged');
      case 'hide':
        final hide = p['isHidden'] != true;
        await api.put('/people/$_id', {'isHidden': hide});
        p['isHidden'] = hide;
        if (!mounted) return;
        snack(context, hide ? 'Hidden from People' : 'Shown in People again');
        if (hide) Navigator.pop(context);
    }
  });

  @override
  Widget build(BuildContext context) {
    final born = DateTime.tryParse('${p['birthDate']}');
    final fav = p['isFavorite'] == true;
    return Scaffold(
      body: TimelineView(
        timeline: _timeline,
        title: Row(
          children: [
            Hero(
              tag: 'person-$_id',
              child: ClipOval(
                child: SizedBox.square(dimension: 36, child: NetImage(api.person(_id), headers: api.headers)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(personName(p) ?? 'Add a name', overflow: TextOverflow.ellipsis),
                  AnimatedSize(
                    duration: durShort,
                    curve: emphasized,
                    child: born == null
                        ? const SizedBox.shrink()
                        : Text('Age ${_age(born)}', style: Theme.of(context).textTheme.bodySmall),
                  ),
                ],
              ),
            ),
          ],
        ),
        header: FutureBuilder(
          future: _suggestions,
          builder: (context, snap) {
            final n = snap.data ?? 0;
            if (n == 0) return const SizedBox(width: double.infinity);
            return Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Card.filled(
                child: ListTile(
                  leading: const Icon(Icons.face_retouching_natural),
                  title: Text(n == 1 ? '1 possible match' : '$n possible matches'),
                  subtitle: Text('Photos that may also be ${personName(p)}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final changed = await Navigator.of(context)
                        .push<bool>(MaterialPageRoute(builder: (_) => _Suggestions(person: p)));
                    if (!mounted) return;
                    setState(() {
                      _suggestions = _countSuggestions();
                    });
                    if (changed == true) _timeline.init();
                  },
                ),
              ),
            );
          },
        ),
        actions: [
          IconButton(
            icon: AnimatedSwitcher(
              duration: durShort,
              transitionBuilder: (child, anim) => ScaleTransition(
                scale: CurvedAnimation(parent: anim, curve: Curves.easeOutBack),
                child: child,
              ),
              child: Icon(
                fav ? Icons.favorite : Icons.favorite_border,
                key: ValueKey(fav),
                color: fav ? Theme.of(context).colorScheme.primary : null,
              ),
            ),
            tooltip: fav ? 'Remove from favourites' : 'Favourite',
            onPressed: () => _run(() async {
              HapticFeedback.lightImpact();
              await api.put('/people/$_id', {'isFavorite': !fav});
              p['isFavorite'] = !fav;
            }),
          ),
          PopupMenuButton<String>(
            onSelected: _menu,
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'name', child: Text('Edit name')),
              PopupMenuItem(value: 'birthday', child: Text(born == null ? 'Set birthday' : 'Change birthday')),
              if (born != null) const PopupMenuItem(value: 'no-birthday', child: Text('Remove birthday')),
              const PopupMenuItem(value: 'cover', child: Text('Choose cover face')),
              const PopupMenuItem(value: 'merge', child: Text('Merge with another person')),
              PopupMenuItem(value: 'hide', child: Text(p['isHidden'] == true ? 'Show in People' : 'Hide from People')),
            ],
          ),
        ],
      ),
    );
  }
}

/// This person's faces; tap one to make it the cover. Pops with the face id.
class _CoverPicker extends StatelessWidget {
  const _CoverPicker({required this.person});
  final Map person;
  @override
  Widget build(BuildContext context) {
    final api = Api.current!;
    return Scaffold(
      appBar: AppBar(title: const Text('Choose cover face')),
      body: FadeFutureBuilder(
        future: api.get('/people/${person['id']}/faces?size=300'),
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final faces = (snap.data as Map)['faces'] as List;
          return GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 110,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
            ),
            itemCount: faces.length,
            itemBuilder: (context, i) {
              final f = faces[i];
              return InkWell(
                customBorder: const CircleBorder(),
                onTap: () => Navigator.pop(context, f['id'] as String),
                child: Container(
                  decoration: f['isRepresentative'] == true
                      ? BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: Theme.of(context).colorScheme.primary, width: 3),
                        )
                      : null,
                  padding: const EdgeInsets.all(3),
                  child: CircleAvatar(
                    backgroundImage: NetworkImage('${api.base}/api/faces/${f['id']}/thumbnail', headers: api.headers),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// "Is this X?" one face at a time: yes, no, or skip. Pops with true when photos were added.
class _Suggestions extends StatefulWidget {
  const _Suggestions({required this.person});
  final Map person;
  @override
  State<_Suggestions> createState() => _SuggestionsState();
}

class _SuggestionsState extends State<_Suggestions> {
  List _items = [];
  var _loading = true;
  var _added = false;
  Api get api => Api.current!;
  String get _id => widget.person['id'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await api.get('/people/$_id/face-suggestions?size=50') as Map;
      if (!mounted) return;
      setState(() {
        _items = r['items'] as List;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        snack(context, '$e');
      }
    }
  }

  Future<void> _act(String action) async {
    final f = _items.first;
    setState(() => _items = _items.sublist(1));
    try {
      await api.post('/people/$_id/face-suggestions/${f['assetFaceId']}/$action', {});
      if (action == 'confirm') _added = true;
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
    if (_items.isEmpty) {
      setState(() => _loading = true);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = personName(widget.person) ?? 'this person';
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _added);
      },
      child: Scaffold(
        appBar: AppBar(title: Text('Is this $name?')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _items.isEmpty
            ? EmptyState(
                icon: Icons.task_alt,
                title: 'All done',
                message: 'No more possible matches for $name.',
              )
            : Column(
                children: [
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: _Face(key: ValueKey(_items.first['assetFaceId']), face: _items.first),
                    ),
                  ),
                  Text('${_items.length} left', style: TextStyle(color: scheme.onSurfaceVariant)),
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.paddingOf(context).bottom + 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(onPressed: () => _act('reject'), child: const Text('No')),
                        ),
                        const SizedBox(width: 8),
                        TextButton(onPressed: () => _act('ignore'), child: const Text('Skip')),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(onPressed: () => _act('confirm'), child: const Text('Yes')),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _Face extends StatelessWidget {
  const _Face({super.key, required this.face});
  final Map face;
  @override
  Widget build(BuildContext context) {
    final api = Api.current!;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        CircleAvatar(
          radius: 96,
          backgroundImage: NetworkImage('${api.base}/api/faces/${face['assetFaceId']}/thumbnail', headers: api.headers),
        ),
        const SizedBox(height: 24),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.network(api.thumb(face['assetId']), headers: api.headers, height: 160, fit: BoxFit.cover),
        ),
      ],
    );
  }
}

/// Bottom sheet listing people to pick from; with `allowNew`, an empty map means "New person".
Future<Map?> pickPerson(BuildContext context, String title, {String? exclude, bool allowNew = false}) async {
  final people = sortPeople(
    ((await Api.current!.get('/people?size=500') as Map)['people'] as List).where((x) => x['id'] != exclude).toList(),
  );
  if (!context.mounted) return null;
  return showModalBottomSheet<Map>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      builder: (context, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(title, style: Theme.of(context).textTheme.titleLarge),
          ),
          Expanded(
            child: GridView.builder(
              controller: scroll,
              padding: const EdgeInsets.all(12),
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 96,
                mainAxisExtent: 6 + 68 + 6 + lineHeight(context, Theme.of(context).textTheme.bodyMedium) + 8,
              ),
              itemCount: people.length + (allowNew ? 1 : 0),
              itemBuilder: (context, i) {
                if (allowNew && i == 0) {
                  return InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => Navigator.pop(context, <String, dynamic>{}),
                    child: const Column(
                      children: [
                        SizedBox(height: 6),
                        CircleAvatar(radius: 34, child: Icon(Icons.person_add_alt)),
                        SizedBox(height: 6),
                        Text('New person'),
                      ],
                    ),
                  );
                }
                final p = people[i - (allowNew ? 1 : 0)];
                return InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => Navigator.pop(context, p),
                  child: Column(
                    children: [
                      const SizedBox(height: 6),
                      personAvatar(p, 34),
                      const SizedBox(height: 6),
                      _FaceName(p),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}

/// Selection on a person's page: these photos show someone else (or a new person).
const moveToPerson = Act('Move to another person', Icons.swap_horiz, _move);
Future<void> _move(BuildContext context, Timeline t, List<Asset> a) async {
  final api = Api.current!;
  final from = t.param('personId')!;
  var to = await pickPerson(context, 'Who is in these photos?', exclude: from, allowNew: true);
  if (to == null || !context.mounted) return;
  if (to.isEmpty) {
    final name = await askText(context, 'New person', 'Name');
    if (name == null) return;
    to = await api.post('/people', {'name': name}) as Map;
  }
  await api.put('/people/${to['id']}/reassign', {
    'data': [
      for (final x in a) {'assetId': x.id, 'personId': from},
    ],
  });
  t.remove({for (final x in a) x.id});
  if (context.mounted) snack(context, 'Moved to ${personName(to) ?? 'the new person'}');
}

class PeopleRow extends StatelessWidget {
  const PeopleRow({super.key, required this.people, this.hero = false});
  final List people;
  final bool hero;
  @override
  Widget build(BuildContext context) {
    if (people.isEmpty) return const SizedBox.shrink();
    final list = sortPeople(people);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Section(
          'People',
          onMore: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PeoplePage(people: people))),
        ),
        SizedBox(
          height: 72 + 12 + lineHeight(context, Theme.of(context).textTheme.titleSmall),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: list.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) => Entrance(
              index: i,
              child: InkWell(
                borderRadius: BorderRadius.circular(40),
                onTap: () => openPerson(context, list[i]),
                child: SizedBox(
                  width: 80,
                  child: Column(
                    children: [
                      personAvatar(list[i], 36, hero: hero),
                      const SizedBox(height: 8),
                      _FaceName(list[i]),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class PeoplePage extends StatelessWidget {
  const PeoplePage({super.key, required this.people, this.hidden = false});
  final List people;
  final bool hidden;
  @override
  Widget build(BuildContext context) {
    final list = sortPeople(people);
    return Scaffold(
      appBar: AppBar(
        title: Text(hidden ? 'Hidden people' : 'People'),
        actions: [
          if (!hidden)
            IconButton(
              icon: const Icon(Icons.visibility_off_outlined),
              tooltip: 'Hidden people',
              onPressed: () async {
                try {
                  // Hidden people come after every visible one: ask for everyone
                  final all = (await Api.current!.get('/people?size=100000&withHidden=true') as Map)['people'] as List;
                  if (!context.mounted) return;
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          PeoplePage(people: all.where((p) => p['isHidden'] == true).toList(), hidden: true),
                    ),
                  );
                } catch (e) {
                  if (context.mounted) snack(context, '$e');
                }
              },
            ),
        ],
      ),
      body: EntranceScope(
        child: GridView.builder(
          padding: const EdgeInsets.all(12),
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 120,
            mainAxisExtent:
                8 +
                88 +
                8 +
                lineHeight(context, Theme.of(context).textTheme.titleSmall) +
                lineHeight(context, Theme.of(context).textTheme.bodySmall) +
                8,
            crossAxisSpacing: 8,
          ),
          itemCount: list.length,
          itemBuilder: (context, i) => Entrance(
            index: i,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => openPerson(context, list[i]),
              child: Column(
                children: [
                  const SizedBox(height: 8),
                  personAvatar(list[i], 44, hero: true),
                  const SizedBox(height: 8),
                  _FaceName(list[i]),
                  Text(
                    '${list[i]['numberOfAssets'] ?? ''}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A face's name centred under it; "Add a name" in a muted colour when unnamed.
class _FaceName extends StatelessWidget {
  const _FaceName(this.person);
  final Map person;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = personName(person);
    return Text(
      name ?? 'Add a name',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: theme.textTheme.titleSmall?.copyWith(color: name == null ? theme.colorScheme.onSurfaceVariant : null),
    );
  }
}
