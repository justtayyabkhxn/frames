import 'dart:convert';
import 'dart:io';

import 'dart:ui' show FontVariation;

import 'package:flutter/material.dart' show ThemeMode, ValueNotifier;
import 'package:shared_preferences/shared_preferences.dart';

// Parkinsans is a variable font: weights are set on its wght axis
const medium = [FontVariation('wght', 500)];
const semibold = [FontVariation('wght', 600)];

/// Talks to Frames on the PC: its Immich-compatible `/api`, authenticated with the pairing code.
class Api {
  Api(this.base, this.key);
  final String base;
  final String key;

  static Api? current;

  /// Signed in. On disconnect only this flips: screens animating out still need `current` to draw.
  static bool active = false;
  static final _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 12)
    // Below the server's keep-alive, so a reused connection is never one it just closed
    ..idleTimeout = const Duration(seconds: 4);

  Map<String, String> get headers => {'x-api-key': key};

  String thumb(String id) => '$base/api/assets/$id/thumbnail?size=thumbnail';
  String preview(String id) => '$base/api/assets/$id/thumbnail?size=preview';
  String video(String id) => '$base/api/assets/$id/video/playback';
  String person(String id) => '$base/api/people/$id/thumbnail';

  Future<dynamic> send(String method, String path, [Object? body]) async {
    final req = await _http.openUrl(method, Uri.parse(path.startsWith('/apps/') ? '$base$path' : '$base/api$path'));
    headers.forEach(req.headers.set);
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    // Writes wait for the PC to finish: a batch of edits takes about a second per photo
    final res = await req.close().timeout(Duration(seconds: method == 'GET' ? 30 : 600));
    final text = await res.transform(utf8.decoder).join();
    if (res.statusCode == 401) throw const ApiError('Wrong pairing code. Scan the QR code again.');
    if (res.statusCode >= 400) {
      throw ApiError(_message(text) ?? 'Frames answered ${res.statusCode}');
    }
    return text.isEmpty ? null : jsonDecode(text);
  }

  static String? _message(String text) {
    try {
      return (jsonDecode(text) as Map)['message'] as String?;
    } catch (_) {
      return null;
    }
  }

  /// Reads retry once: phones on Wi-Fi power saving often drop the first connection. A slow answer is not
  /// retried: the PC is still working on the first request.
  Future<dynamic> get(String path) =>
      send('GET', path).catchError((_) => send('GET', path), test: (e) => e is SocketException);
  Future<dynamic> post(String path, Object body) => send('POST', path, body);
  Future<dynamic> put(String path, Object body) => send('PUT', path, body);
  Future<dynamic> delete(String path, Object body) => send('DELETE', path, body);

  /// Checks the address and code before saving them.
  static Future<Api> connect(String base, String key) async {
    final api = Api(base, key);
    try {
      await api.get('/server/ping');
    } on ApiError {
      rethrow;
    } catch (_) {
      throw ApiError('Can\'t reach Frames at $base.\nIs the phone on the same Wi-Fi as the PC, and is Frames running?');
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('base', base);
    await prefs.setString('key', key);
    active = true;
    return current = api;
  }

  static Future<Api?> restore() async {
    final prefs = await SharedPreferences.getInstance();
    Settings.theme.value = ThemeMode.values.byName(prefs.getString('theme') ?? 'system');
    Settings.memories.value = prefs.getBool('memories') ?? true;
    Settings.slideshow.value = prefs.getInt('slideshow') ?? 5;
    final base = prefs.getString('base'), key = prefs.getString('key');
    current = base == null || key == null ? null : Api(base, key);
    active = current != null;
    return current;
  }

  static Future<void> forget() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('base');
    await prefs.remove('key');
    active = false;
  }

  /// A scanned QR code (`http://192.168.1.23:7310/pair?key=ABCD...`) or a typed address and code.
  static (String, String)? parse(String text, [String? code]) {
    var t = text.trim();
    if (t.isEmpty) return null;
    if (!t.contains('://')) t = 'http://$t';
    final uri = Uri.tryParse(t);
    if (uri == null || uri.host.isEmpty) return null;
    final key = (code ?? uri.queryParameters['key'] ?? '').toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    if (key.isEmpty) return null;
    final port = uri.hasPort ? uri.port : 7310;
    return ('${uri.scheme}://${uri.host}:$port', key);
  }
}

/// The app's own preferences, kept on the phone.
class Settings {
  static final theme = ValueNotifier(ThemeMode.system);
  static final memories = ValueNotifier(true);

  /// Seconds per photo in a slideshow.
  static final slideshow = ValueNotifier(5);

  static Future<void> setTheme(ThemeMode m) async {
    theme.value = m;
    await (await SharedPreferences.getInstance()).setString('theme', m.name);
  }

  static Future<void> setMemories(bool on) async {
    memories.value = on;
    await (await SharedPreferences.getInstance()).setBool('memories', on);
  }

  static Future<void> setSlideshow(int seconds) async {
    slideshow.value = seconds;
    await (await SharedPreferences.getInstance()).setInt('slideshow', seconds);
  }
}

class ApiError implements Exception {
  const ApiError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// One photo or video. `date` is the wall-clock time it was taken, kept in a UTC DateTime.
class Asset {
  Asset({
    required this.id,
    required this.ratio,
    required this.date,
    required this.isVideo,
    this.duration,
    this.favorite = false,
    this.live,
    this.added,
  });
  final String id;
  final double ratio;
  DateTime date;
  final bool isVideo;
  final int? duration;
  bool favorite;

  /// The video half of a motion (live) photo.
  final String? live;

  /// When Frames first saw the file (timelines ordered by date added).
  final DateTime? added;

  /// Frames' own file id, encoded in the UUID (see standalone/lib/immich/ids.mjs).
  int get fileId {
    final p = id.split('-');
    return int.parse(p[1] + p[2].substring(1) + p[3].substring(1) + p[4].substring(6), radix: 16);
  }

  factory Asset.fromJson(Map<String, dynamic> j) {
    final w = (j['width'] as num?)?.toDouble(), h = (j['height'] as num?)?.toDouble();
    return Asset(
      id: j['id'],
      ratio: w != null && h != null && h > 0 ? w / h : 1,
      date: DateTime.parse(j['localDateTime'] ?? j['fileCreatedAt']),
      isVideo: j['type'] == 'VIDEO',
      duration: (j['duration'] as num?)?.toInt(),
      favorite: j['isFavorite'] == true,
      live: j['livePhotoVideoId'],
    );
  }

  /// Timeline buckets come as columns: one list per field.
  static List<Asset> fromColumns(Map<String, dynamic> c) => [
    for (var i = 0; i < (c['id'] as List).length; i++)
      Asset(
        id: c['id'][i],
        ratio: (c['ratio'][i] as num).toDouble(),
        date: DateTime.parse(c['fileCreatedAt'][i])
            .add(Duration(minutes: ((c['localOffsetHours'][i] as num? ?? 0) * 60).round())),
        isVideo: c['isImage'][i] == false,
        duration: (c['duration'][i] as num?)?.toInt(),
        favorite: c['isFavorite'][i] == true,
        live: (c['livePhotoVideoId'] as List?)?[i],
        added: DateTime.tryParse('${(c['createdAt'] as List?)?[i]}'),
      ),
  ];
}

String formatDuration(int ms) {
  final s = ms ~/ 1000;
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = (s % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$sec' : '$m:$sec';
}
