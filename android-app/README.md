# Frames for Android

Your Frames library (on your Windows PC) on your phone, in a Google Photos–style app. The photos stay on the PC; the phone browses them over your home Wi-Fi.

## Connect

1. Start Frames on the PC (`frames.cmd`). Its window shows a QR code, the network address and a pairing code.
2. Put the phone on the same Wi-Fi.
3. In the app tap **Scan QR code**, or **Enter address instead** and type the address (`192.168.1.23:7310`) and the pairing code (`K7QF-M2XA-9P3B`; dashes and case don't matter).

The app checks the address and code, then remembers them. *Photos → computer icon → Disconnect* forgets them.

The QR code holds `http://<pc-ip>:7310/pair?key=<code>`, so a plain phone camera opens Frames' web UI in the browser too.

## What it does (v0.4)

| Screen | Google Photos pattern |
|---|---|
| Connect | Scan QR code (camera, `mobile_scanner`) or type address and code |
| Photos | Timeline grouped by day; **pinch** to switch between days and compact months (animated; columns follow the screen width, so landscape gets more); fast **scrubber** on the right edge with a month bubble; pull to refresh; "N years ago" memory cards on top |
| Selection | Long-press a photo and slide across others to select them all (with haptics); tap more or tick a whole day; favourite, download, add to album, archive, move to the Bin; edit description, date (set or shift), location, add tags, refresh from file |
| Viewer | Hero animation from the grid; swipe between photos; pinch and double-tap zoom; **swipe down to close**; tap to hide the controls (immersive); favourite, download, delete, info sheet (date, file, camera, place); menu: add to album, archive, edits, slideshow, Show in Photos (from albums, people, search, memories); motion photos play in place; videos play with a scrub bar |
| Info sheet | Star rating, description, date and time zone, place (map picker with place search), tags (add/remove), albums it's in, faces (tap a person; long-press to move, new person, remove). Edits are written into the file on the PC |
| Collections | Shortcuts: Favourites, Videos, Map, Folders, Tags, Archive, Bin. People (see all, rename), Places (see all), Albums (new, rename, delete: long-press) |
| Map | Your photos on Frames' own offline map tiles, grouped into thumbnails that split as you zoom; tap a group to see its photos |
| Folders | The library's folders on the PC: subfolders, then that folder's photos |
| Archive / Bin | Unarchive; restore or delete forever; empty the Bin |
| Search | Smart search ("dogs on the beach") when the PC has the AI engine, file names otherwise; people, places and suggestions before you type |
| Free up space | Duplicates and bursts (tap the ones to keep, the rest go to the Bin), large files, screenshots; shows how much space it frees |
| Search filters | Photos/videos, favourites, date range, place, camera, people; work with or without search text |
| Albums | Menu: rename, oldest/newest first, delete; select photos to remove them or use one as the cover |
| People | Menu: name, merge with another person, hide; Hidden people to show them again; select a photo as their profile picture |
| Share | Android share sheet for one or many photos (originals are downloaded first) |
| Settings | Library status with live scan/index progress, Rescan library, theme (system/light/dark), memories on/off, slideshow speed, disconnect |
| Videos | The original plays when the phone can decode it; otherwise Frames converts it on the PC (HLS) |
| Download | Saves the original into the phone's gallery (Pictures/Frames, Movies/Frames); HEIC/RAW arrive as Frames' JPEG |

Albums, names, favourites, archive and Bin are the same data the web app shows: a change on the phone is in the browser at once, and the other way round.

Look and feel: the same typeface as the web app (Parkinsans, OFL, `fonts/`), Material 3 with light and dark themes, an adaptive app icon (with an Android 13 themed version), fade-through between tabs, predictive back, and animated pinch levels.

Months load lazily as they scroll into view (`/timeline/bucket`), so large libraries open fast; unloaded months show grey placeholders of the right size.

## Build and run

Needs Flutter 3.47+ and an Android SDK (`flutter doctor`).

```powershell
cd android-app
flutter pub get
flutter run                       # phone with USB debugging, or a running emulator
flutter build apk --release       # -> build\app\outputs\flutter-apk\app-release.apk
flutter analyze                   # must stay clean
```

The release build is signed with the debug key for now (see `android/app/build.gradle.kts`); add a real keystore before publishing.

Emulator note: an emulator reaches the PC at `10.0.2.2`, but Frames treats that as a local request and only answers to `localhost` names there. Connect the emulator to the PC's LAN address (the one in the QR code) instead, which exercises the real pairing path.

## Code

```
lib/
  main.dart       app, theme (Material 3, Google blue seed, light/dark), connect ↔ home switch
  api.dart        HTTP client (x-api-key header), saved connection, QR/address parsing, Asset model
  connect.dart    connect screen, QR scanner, logo
  home.dart       bottom navigation; Photos tab, memories, Collections, Search
  timeline.dart   Timeline (month buckets, lazy loading) and TimelineView (grid, pinch, scrubber, selection)
  actions.dart    favourite, download, album, archive, Bin, restore: shared by the grid and the viewer
  collections.dart Collections tab, people, places, folders, tags, Bin, albums
  map.dart        map with clustered photo pins
  viewer.dart     full-screen pager, zoom, swipe to dismiss, video, motion photos, slideshow
  info.dart       info sheet: rating, description, date, place, tags, albums, faces
  edit.dart       metadata edits (description, date, location picker, tags, refresh) for one photo or a selection
```

Dependencies: `mobile_scanner` (QR), `video_player` (videos), `shared_preferences` (saved connection), `flutter_map` + `latlong2` (map). Images use Flutter's own `Image.network` with the auth header (in-memory cache). Downloads use a small native hook in `MainActivity.kt` (channel `frames/save`, MediaStore, no storage permission), which is why the app needs Android 10 or newer.

## Server API used

Frames serves an Immich-compatible API under `/api`. Every request from the phone carries `x-api-key: <pairing code>`; without it the PC answers `401`.

| Call | Used for |
|---|---|
| `GET /server/ping` | Checking address and code when connecting |
| `GET /timeline/buckets?visibility=timeline&order=desc` | Months and their photo counts |
| `GET /timeline/bucket?...&timeBucket=YYYY-MM-01` | One month's photos (columnar) |
| `GET /assets/:id/thumbnail?size=thumbnail\|preview` | Grid (250 px) and viewer (1440 px) images |
| `GET /assets/:id/video/playback` | Video stream (supports Range) |
| `GET /assets/:id` | Info sheet |
| `PUT /assets/:id`, `PUT /assets` (rating, description, date, time zone, GPS) | Edits, written into the file's EXIF by the PC |
| `GET /search/places?name=` | Place search in the location picker |
| `PUT /tags`, `PUT /tags/assets`, `DELETE /tags/:id/assets` | Add and remove tags |
| `GET /albums?assetId=`, `GET /faces?id=`, `PUT`/`DELETE /faces/:id`, `POST /people` | Info sheet albums and faces; move a face |
| `POST /assets/jobs` | Refresh from file |
| `PUT /assets/favorites`, `DELETE /assets` | Favourite, move to Bin |
| `GET /memories`, `/people`, `/albums` | Memories, People, Albums |
| `POST /search/smart`, `POST /search/metadata` | Search |
| `GET /assets/:id/original` | Download to the phone |
| `PUT /assets` (visibility), `POST /trash/restore/assets`, `POST /trash/empty` | Archive, restore, empty Bin |
| `POST /albums`, `PUT /albums/:id/assets`, `PATCH`/`DELETE /albums/:id` | New album, add to album, rename, delete |
| `PUT /people/:id` | Name a person |
| `GET /search/cities`, `/view/folder/unique-paths`, `/view/folder`, `/tags`, `/map/markers` | Places, Folders, Tags, Map |
| `GET /apps/memories/api/map/tiles/{z}/{x}/{y}.png` | Map tiles (rendered by Frames, works offline) |

Collections reuse the timeline with filters: `isFavorite=true`, `type=VIDEO`, `visibility=archive`, `isTrashed=true`, `personId=`, `albumId=`, `tagId=`, `city=`, `bbox=` (map).

## Roadmap

Next, roughly in order:

1. Tune scroll performance on 50k+ libraries (thumbnail disk cache, prefetch).
2. Find the PC automatically on the network (mDNS) so typing an address is rarely needed.
3. Share a photo to other apps.
4. Edit photos (rotate, crop) and dates/locations.
5. People: merge and hide; album sharing is not planned (single user).
6. Back up the phone's camera roll to the PC (needs an upload endpoint in Frames).
7. Real app icon and splash, release signing, Play Store listing.

## Reference

`ref/` holds the Google Photos APK as a visual and interaction reference only. It is git-ignored and must never be committed or shipped; no code or assets come from it.
