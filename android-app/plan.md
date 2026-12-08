# Android parity with the web app

Goal: everything that works in the web app (Gallery, served at `http://<pc>:7310/`) also works in the Android app, in the Android app's own look (Material 3, Parkinsans, bottom sheets, the existing viewer and selection patterns).

Status: Phases 1–6 built (2026-11-17). Phase 1 tested on the phone; 2–6 installed, testing. "Recently added" (2026-12-08): Collections shortcut on `/timeline/buckets?orderBy=createdAt`, grouped by date added.

## Ground rules

- Only features that **work** in the web app against the Frames backend. Features that are broken or switched off in Frames' web app too are out (see "Not in scope").
- Same data as the web app: every change goes through the Immich-compatible `/api` (`standalone/lib/immich/*.mjs`), so a change on the phone shows in the browser and the other way round.
- UI follows the existing app: actions go in `actions.dart` (`Act`, `actionsFor(kind)`), so they appear both in the viewer bar/menu and in multi-select. Details go in the viewer's info sheet (`showInfo` in `viewer.dart`). New screens are pushed routes like `FolderPage`/`TagsPage` in `collections.dart`.
- Metadata edits (rating, description, date, GPS) are written into the photo file's EXIF by the backend; the app only calls the API.
- No new Flutter packages without asking first (check `pubspec.yaml`; reuse what is there).
- Keep files small: split `collections.dart` (760 lines) and `viewer.dart` (570 lines) when adding to them, e.g. `people.dart`, `albums.dart`, `info.dart`, `edit.dart`.

## Phase 1: Photo details and editing

| Feature | Android UI | API |
|---|---|---|
| Star rating 0–5 | Stars row in the info sheet | `PUT /assets/:id` `{rating}` |
| Description | Tap to edit in the info sheet; bulk in selection menu | `PUT /assets/:id` `{description}`; bulk `PUT /assets` `{ids, description}` |
| Date and time | Info sheet date row opens date and time pickers (+ time zone); selection menu "Edit date" with "set" or "shift by" | `PUT /assets/:id` `{dateTimeOriginal, timeZone}`; bulk `PUT /assets` `{ids, dateTimeOriginal}` or `{ids, dateTimeRelative}` |
| Location | Info sheet place row opens a map picker (reuse `map.dart` tiles) with place search; also bulk | `PUT /assets/:id` `{latitude, longitude}`; bulk `PUT /assets`; search `GET /search/places?name=` |
| Tags | Chips in the info sheet with add/remove; selection menu "Tag" | `GET /tags`, `PUT /tags` (create), `PUT /tags/assets` (bulk add), `PUT /tags/:id/assets`, `DELETE /tags/:id/assets` |
| In albums | List in the info sheet; tap opens the album | `GET /albums?assetId=` |
| Faces in photo | People row in the info sheet; long-press a face: "Move to another person", "New person", "Remove" | `GET /faces?id=<assetId>`, `PUT /faces/:id` `{id: personId}`, `POST /people`, `DELETE /faces/:id` |
| Motion (live) photos | Play button in the viewer when `livePhotoVideoId` is set; plays the paired video in place | `GET /assets/:livePhotoVideoId/video/playback` |
| Slideshow | Viewer menu "Slideshow": auto-advance, tap to stop, interval in Settings | client-side |
| Re-index file | Viewer menu "Refresh" | `POST /assets/jobs` `{assetIds, name}` |
| Show in Photos | Viewer menu when opened from an album, person, search or memory: jump the Photos tab to that day | client-side + `/timeline/buckets` |

## Phase 2: People

| Feature | Android UI | API |
|---|---|---|
| Birthday | Person menu "Set birthday" (date picker); show age on the person page | `PUT /people/:id` `{birthDate}` |
| Favourite person | Person menu star; favourites first in People | `PUT /people/:id` `{isFavorite}` |
| Face suggestions | Person page banner "N possible matches" opens a review grid: confirm / not them / skip | `GET /people/:id/face-suggestions`, `POST …/confirm`, `…/reject`, `…/dismiss`, `…/ignore` (check exact paths in `people.mjs`) |
| Move photos to another person | Selection action on a person's page: pick a person or "New person" | `PUT /people/:id/reassign`, `POST /people` |
| Cover face | Person menu "Choose cover face": grid of that person's faces | `GET /people/:id/faces`, `PUT /people/:id/representative-face` |
| Name clash | Renaming to an existing name offers "Merge" (the server rejects duplicates) | `PUT /people/:id`, `POST /people/:id/merge` |

## Phase 3: Albums, memories, browsing

| Feature | Android UI | API |
|---|---|---|
| Album description | Under the album title; menu "Edit description" | `PATCH /albums/:id` `{description}` |
| Album map | Album menu "Map": the existing map screen limited to the album | `GET /albums/:id/map-markers` |
| Memory player | Tapping a memory card opens a full-screen story: progress bars, auto-advance, tap left/right, hold to pause, swipe down to close | `GET /memories`, `GET /memories/:id` |
| Recently added | Shortcut in Collections | timeline ordered by file creation (check the web's query) |

## Phase 4: Search

| Feature | Android UI | API |
|---|---|---|
| More filters | Add to the existing filter sheet: tags, rating, lens, in an album / not in any album | `POST /search/metadata`, `GET /search/suggestions?type=…`, `GET /search/suggestions/filters` |
| Description search | Toggle "Search descriptions" when the AI is off or as a mode | `POST /search/metadata` `{description}` |
| Quick jump | Albums, people and places matching the typed text, shown above the results | `GET /albums/names`, `GET /search/person?name=`, `GET /search/places?name=` |
| Result facets | Chips with counts above smart-search results (AI only) | `POST /search/smart/facets` |

## Phase 5: Utilities (in Free up space / Collections)

| Feature | Android UI | API |
|---|---|---|
| Rewind | "This day in past years": swipe through each year's photos, keep or delete | `GET /cleanup/rewind/:md`, `GET /cleanup/rewind/:md/:year`, `POST /cleanup/commit` |
| Add locations | List of days with photos that have no GPS; pick a place for a day or a selection | `POST /search/metadata` (no GPS), `GET /search/places`, `PUT /assets` |
| Cleanup calendar | Month calendar of cleanup suggestions | `GET /cleanup/calendar` |
| Duplicates (AI) | Check whether the existing cleanup duplicates queue matches the web's `/duplicates` review; add "Not duplicates" (dismiss) | `GET /duplicates`, `POST /duplicates/resolve`, `DELETE /duplicates/:id` |

## Phase 6: Settings and library tools

| Feature | Android UI | API |
|---|---|---|
| Usage statistics | Settings: photos, videos, size; activity calendar | `GET /assets/statistics`, `GET /server/statistics`, `GET /users/me/calendar-heatmap` |
| Backup and restore | Settings: list exports, create, restore, delete | `GET/POST /api/frames/exports`, `…/export`, `…/import`, `DELETE …/exports/:name` (see `standalone/lib/backup.mjs`) |
| Library jobs | Settings: queues with progress; "Rescan" (already there) | `GET /queues`, `GET /jobs`, `PUT /jobs/:name` |
| Face cleanup | Settings → People tools: run a scan, review mixed clusters per person, resolve / decline / undo | `/admin/face-repair/*` (see `standalone/lib/immich/face-repair.mjs`) |
| Download settings, feature toggles | Only those that make sense on a phone (e.g. ratings on/off, memories on/off) | `GET/PUT /users/me/preferences` |

## Not in scope (broken or off in Frames' web app too)

Share links, uploads, photo editor / crop / rotate, stacks, drawing a new face box, "view similar", OCR, full-path search, locked folder, spaces, sharing and partners, album activity, memory save/delete, link/unlink live photos, avatar, blurry queue, classification scan, workflows, multi-user admin pages. Revisit if the backend gains them.

## Per phase: done when

- Each feature works against a real Frames instance on the phone, and the same change is visible in the web app.
- `flutter analyze` is clean.
- `README.md` "What it does" table updated; version bumped in `pubspec.yaml`.

## Tooling on this PC

- Flutter: `D:\flutter-new\bin\flutter.bat` (3.47; `D:\flutter` is 3.44, too old). Not on PATH.
- Release build failing with "Could not close incremental caches" (pub cache on C:, project on D:): `cd android; .\gradlew.bat assembleRelease -Pkotlin.incremental=false`.
- Android SDK and `adb`: `%LOCALAPPDATA%\Android\Sdk`; a USB phone is usually attached (`adb devices`).
- Build and install: `cd android-app`, `flutter run` (or `flutter build apk --release`).
- Backend reference: route list in `standalone/lib/immich/*.mjs` (`A.get('/path', …)`); request shapes are easiest to copy from the web app's `@immich/sdk` calls in `gallery/web/src`.
