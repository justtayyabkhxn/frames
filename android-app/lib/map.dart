import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'api.dart';
import 'collections.dart';
import 'widgets.dart';

typedef _Pin = ({String id, LatLng at});

/// Photos on a map, grouped into thumbnails that split apart as you zoom in. Tiles come from Frames on the PC.
class MapPage extends StatefulWidget {
  const MapPage({super.key, this.title = 'Map', this.source = '/map/markers', this.scope = 'visibility=timeline'});
  final String title;

  /// Where the pins come from, and the timeline query a tapped group opens within.
  final String source, scope;
  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  final _map = MapController();
  late final Future<List<_Pin>> _pins = _load();

  Future<List<_Pin>> _load() async {
    final list = await Api.current!.get(widget.source) as List;
    return [
      for (final m in list)
        if (m['lat'] != null && m['lon'] != null)
          (id: m['id'] as String, at: LatLng((m['lat'] as num).toDouble(), (m['lon'] as num).toDouble())),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final api = Api.current!;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: FutureBuilder(
        future: _pins,
        builder: (context, snap) {
          if (snap.hasError) {
            return EmptyState(icon: Icons.cloud_off_outlined, title: "Couldn't load the map", message: '${snap.error}');
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final pins = snap.data!;
          if (pins.isEmpty) {
            return const EmptyState(
              icon: Icons.map_outlined,
              title: 'No photos with a location yet',
              message: 'Add a location from a photo\'s details, or with "Add locations" in Free up space.',
            );
          }
          return FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCameraFit: pins.length == 1
                  ? null
                  : CameraFit.coordinates(
                      coordinates: [for (final p in pins) p.at],
                      padding: const EdgeInsets.all(48),
                      maxZoom: 14,
                    ),
              initialCenter: pins.first.at,
              initialZoom: 12,
              minZoom: 2,
              maxZoom: 19,
              interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
            ),
            children: [
              TileLayer(
                urlTemplate: '${api.base}/apps/memories/api/map/tiles/{z}/{x}/{y}.png',
                tileProvider: NetworkTileProvider(headers: api.headers),
                userAgentPackageName: 'dev.frames.app',
              ),
              _Clusters(pins: pins, map: _map, scope: widget.scope),
              const Align(
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: EdgeInsets.all(6),
                  child: Text('© OpenStreetMap contributors', style: TextStyle(fontSize: 11)),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Clusters extends StatefulWidget {
  const _Clusters({required this.pins, required this.map, required this.scope});
  final List<_Pin> pins;
  final MapController map;
  final String scope;
  @override
  State<_Clusters> createState() => _ClustersState();
}

class _ClustersState extends State<_Clusters> {
  Object? _key;
  late Widget _layer;

  @override
  Widget build(BuildContext context) {
    final cam = MapCamera.of(context);
    // Every frame of a pan or pinch lands here: regroup only when the zoom level (or theme) changes, and hand
    // MarkerLayer the same widget otherwise, so it keeps its projected points too
    final key = (cam.zoom.floor(), Theme.of(context).colorScheme);
    if (key == _key) return _layer;
    _key = key;
    const cell = 72.0;
    final groups = <(int, int), List<_Pin>>{};
    for (final p in widget.pins) {
      final o = cam.projectAtZoom(p.at, key.$1.toDouble());
      groups.putIfAbsent((o.dx ~/ cell, o.dy ~/ cell), () => []).add(p);
    }
    final api = Api.current!;
    final scheme = key.$2;
    final count = Theme.of(context).textTheme.labelMedium?.copyWith(
      color: scheme.onPrimary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    const shadow = [BoxShadow(offset: Offset(0, 2), blurRadius: 6, color: Colors.black26)];
    // One photo: its thumbnail; a group: a count in a primary circle
    return _layer = MarkerLayer(
      markers: [
        for (final g in groups.values)
          Marker(
            point: g.first.at,
            width: 48,
            height: 48,
            child: GestureDetector(
              onTap: () => _open(g),
              child: Center(
                child: g.length == 1
                    ? Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.white, width: 2),
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: shadow,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.network(api.thumb(g.first.id), headers: api.headers, fit: BoxFit.cover),
                        ),
                      )
                    : Container(
                        width: 44,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          shape: BoxShape.circle,
                          border: Border.all(color: scheme.surface, width: 2),
                          boxShadow: shadow,
                        ),
                        child: FittedBox(
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Text(g.length > 999 ? '999+' : '${g.length}', style: count),
                          ),
                        ),
                      ),
              ),
            ),
          ),
      ],
    );
  }

  /// A crowded group zooms in; a small one (or at street level) opens its photos.
  void _open(List<_Pin> g) {
    final zoom = widget.map.camera.zoom;
    if (g.length > 30 && zoom < 16) {
      widget.map.move(g.first.at, min(zoom + 2.5, 19));
      return;
    }
    final lats = g.map((p) => p.at.latitude), lons = g.map((p) => p.at.longitude);
    const pad = 0.0005;
    final bbox = [lons.reduce(min) - pad, lats.reduce(min) - pad, lons.reduce(max) + pad, lats.reduce(max) + pad];
    openCollection(
      context,
      g.length == 1 ? '1 photo here' : '${g.length} photos here',
      'withCoordinates=true&${widget.scope}&order=desc&bbox=${bbox.join(',')}',
    );
  }
}
