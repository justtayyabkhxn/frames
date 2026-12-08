# Project Context

This file should be human-readable - less tokens.
Keep it concise, short bullets, no wrapping.

## What this is
- Frames: offline desktop photo library; started as a fork of Nextcloud Memories (AGPL-3.0).
- UI: Gallery's SvelteKit web app (Immich fork) vendored in `gallery/`, served by a local Node backend (`standalone/`) that answers the Immich `/api`.
- Setup steps: `SETUP.md`. Product context: `PRODUCT.md`.

## Development
- Use the portable Node: `tools/node/node.exe` (Node 24); tools come from `node standalone/setup.mjs`.
- Build UI: `node standalone/build-gallery.mjs` (pnpm via corepack; writes `gallery/web/build`); `frames.cmd` rebuilds it when sources are newer.
- Gallery sync: `standalone/sync-gallery.mjs` + `gallery-overlay.mjs`; Frames' own UI files in `standalone/gallery-files/`.
- Run: `frames.cmd` or `node standalone/server.mjs --dir <photos> [--no-open] [--local]`; `PORT`, `FRAMES_DATA`, `FRAMES_SKIP_SETUP` env overrides.
- The server loads code at start: restart it after backend changes.
- First run: `frames.cmd` bootstraps Node (`standalone/bootstrap-node.ps1`), then `standalone/install.mjs` runs the missing setup steps; terminal UI in `lib/ui.mjs`.
- Checks: `node standalone/test-all.mjs` runs all (CI: `.github/workflows/test.yml`): `standalone/test.mjs`, `map-test.mjs`, `media-test.mjs`, `ai-test.mjs`, `ui-test.mjs`, `lan-test.mjs`, `immich-*-test.mjs`.
- Format: `tools/node/node.exe gallery/node_modules/.pnpm/prettier@3.9.10/node_modules/prettier/bin/prettier.cjs --write <files>` before committing.
- Never install new deps without explicit user consent.
- Never read built JS in `gallery/web/build` (or a leftover `js/`); exclude it from grep etc.
- Existing installs update with a plain `git pull`: keep DB changes additive, keep old routes (`/apps/memories/api/map/tiles`, `frames/status`, `frames/rescan`, `video/transcode`, lens `index.php/...`).

## Architecture (`standalone/lib/`)
- `lan.mjs` + `qr.mjs`: phone access; listens on the LAN, non-loopback requests need the pairing code (`x-api-key`, Bearer, or `/pair` cookie); terminal QR. `--local` turns it off.
- `db.mjs`: SQLite (`node:sqlite`); `indexer.mjs`: scan + exiftool metadata; `previews.mjs`: ffmpeg thumbnails.
- `library.mjs`: move/trash/archive keeping disk and index in sync; Bin in `data/trash`; archive is a mark (`nodes.archived`).
- `immich/*.mjs`: Immich API, one file per area; `backup.mjs`: metadata export/import.
- `api.mjs` (shared timeline filter, previews, EXIF writes, frames status/rescan), `map.mjs` + `map-tiles.mjs` + `places-data.mjs` (places, offline tiles at `/api/map/tiles`), `media*.mjs` (HLS for Android), `duplicates.mjs`, `ai*.mjs` (faces; spawns `lens/`).
- exiftool calls go through `tools.mjs` `exiftool()` (UTF-8 argfile; Windows-safe).
- Data in `data/` (db, previews, lens index, config); never in git.

## Code Style
Very important.
- Keep code concise and clean.
- Minimal or zero comments when things are obvious.
- Use `git commit -s`.
  - Message looks like: `<type>(<scope>): <imperative description>`.
  - Types like fix, feat, chore, test, etc.
  - Include few lines of description.

## Git
- Work directly on `master`; linear history only (rebase, never merge commits).
- Never force-push `master`.

## Android app (`android-app/`)
- Flutter 3.47+ with an Android SDK; build and run steps in `android-app/README.md`.
- Talks to the Immich-compatible `/api` with header `x-api-key: <pairing code>`.
- `ref/` holds the Google Photos APK for reference only; never commit it.
