# Frames

**A private, offline photo library for your PC.**

Point Frames at a folder of photos and videos. It indexes every file once, then lets you browse the whole library in your browser, Google Photos–style: by date, folder, place, person and album, with search by description. Nothing leaves your computer: no account, no cloud, no server to maintain.

> Frames started as a fork of [Memories](https://github.com/pulsejet/memories) by Varun Patil and contributors (AGPL-3.0). Its web interface is the one from Gallery, a fork of [Immich](https://github.com/immich-app/immich) (AGPL-3.0), served by a small local Node.js server instead of the Immich server.

## Contents

- [Features](#features)
- [Quick start](#quick-start)
- [Using Frames](#using-frames)
- [On your phone](#on-your-phone)
- [Privacy and data](#privacy-and-data)
- [How it works](#how-it-works)
- [Development](#development)
- [Troubleshooting](#troubleshooting)
- [License and credits](#license-and-credits)

## Features

**Browse**

- Timeline sorted by date taken, with a date scrubber and "On this day"
- Folders, Favorites, Videos, Albums and Tags
- Map and Places, with offline reverse geocoding from OpenStreetMap boundaries
- Light and dark themes that follow Windows

**Find** (AI runs locally on your CPU)

- People: faces grouped automatically; name and merge them
- Explore and smart search: describe what you want, like "dog on the beach"

**View**

- Photos, panoramas and live photos
- Video playback; the Android app streams videos as HLS, transcoded on the fly when it cannot play the format

**Organize and edit**

- Edit dates, locations, ratings, tags and other metadata
- Move, archive, delete and restore from Trash
- Rescan for new, changed or deleted files; download a selection as ZIP

Sharing links and multi-user features are not included: Frames is single-user and local by design.

## Quick start

Requirements: Windows 10 or 11 (x64) and an internet connection during the first run only. Plan for about 1 GB of disk for tools and dependencies, plus about 4.5 GB for the AI features. Nothing else needs to be installed first, not even Node.js.

1. Get Frames: `git clone https://github.com/justtayyabkhxn/frames.git`, or download the ZIP from GitHub and unpack it.
2. Double-click `frames.cmd` (or run `.\frames.cmd` in a terminal).

That is all. On the first run `frames.cmd` sets up everything by itself, with live progress for each download:

1. **Node.js runtime:** a portable, checksum-verified Node 24.
2. **Portable tools:** exiftool, ffmpeg and offline place names.
3. **Web interface:** installs the UI libraries and builds the app.
4. **AI engine and models:** Python, CPU-only PyTorch, and the face and search models.
5. **Your photo folder:** it asks which folder to use. Pick your Pictures folder with its number, choose _Browse…_ for a Windows folder window, or drag the folder into the window and press Enter. Esc clears what you typed, Ctrl+C quits.

Then Frames opens in your browser. Later starts skip all of this and open straight away. After an update (`git pull`, or a newer copy over the folder), the next start rebuilds the web interface; if that fails, the previous one keeps working.

- Everything is kept inside the Frames folder (`tools\`, `data\`); nothing is installed system-wide.
- Finished steps are not repeated: if setup stops, for example because the internet dropped, press R in the window (or run `frames.cmd` again) to continue.
- If only the AI step fails, Frames starts anyway and retries it on the next start.
- The full setup log is in `tools\install.log`.

Want to run the steps by hand, or on Linux/macOS? See **[SETUP.md](SETUP.md)**.

## Using Frames

Start Frames with `frames.cmd` every time. To use a different photo folder:

```powershell
.\frames.cmd --dir "D:\Photos"
```

Frames opens at `http://localhost:7310`. The first run indexes your library in the background; the status pill at the top shows progress, and you can browse while it works.

The Frames window shows the same live status: the links and pairing code, library progress with speed and time left, what the AI is doing, and which phones connected. Single keys act on it:

| Key    | Does                                                             |
| ------ | ---------------------------------------------------------------- |
| O      | Open Frames in the browser                                       |
| Q      | Show the QR code for phones again                                |
| R      | Rescan the photo folder                                          |
| F      | Open the photo folder in Explorer                                |
| ?      | Help: options, settings, where data and logs are                 |
| Ctrl+C | Stop Frames (at any point, also during setup); the window closes |

Starting `frames.cmd` again while Frames runs opens the browser and shows the running Frames' links and status; it changes nothing. You can also drop a folder onto `frames.cmd` to start with that folder.

| Option           | Effect                                                                                                                                                                                                                              |
| ---------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `--dir <folder>` | Photo folder to use, remembered for next time. Switching to another library starts a fresh index (Frames asks first when albums, tags or favorites would be emptied); the same library under another drive letter keeps everything. |
| `--no-open`      | Do not open the browser.                                                                                                                                                                                                            |
| `--local`        | Only this PC can open Frames (no phone access, no QR code).                                                                                                                                                                         |
| `--help`         | Show the options and settings.                                                                                                                                                                                                      |
| `PORT`           | Environment variable: use a port other than 7310.                                                                                                                                                                                   |
| `FRAMES_DATA`    | Environment variable: keep the data folder somewhere other than `data\`.                                                                                                                                                            |

To run Frames on another PC without installing anything there, build a portable copy:

```powershell
node standalone\package.mjs --zip              # -> dist\Frames and dist\Frames.zip
```

## On your phone

When Frames starts, its window shows a **QR code** beside the network address and a **pairing code**:

```
 ━━ ·●· Frames is running ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━ up 2h14m
   [QR code]   This PC   http://localhost:7310/
               Phone     http://192.168.1.23:7310
               Code      K7QF-M2XA-9P3B
               Folder    D:\Photos
               Library   √ up to date · 40,231 photos · 2,104 videos
               AI        ·●· finding faces · 1,920 done · 1,940 faces
   O open  Q QR code  R rescan  F photo folder  ? help  Ctrl+C stop
```

In a small window the QR code is printed above instead. Once a phone has paired, it folds away; Q shows it again.

- **Frames app for Android** (`android-app/`): tap _Scan QR code_, or _Enter address_ and type the address and pairing code.
- **Any phone browser**: scan the QR code with the camera. The browser remembers the pairing.
- The phone must be on the same Wi-Fi as the PC. If it can't connect, allow Node.js on _private networks_ in Windows Firewall (Windows asks the first time Frames starts).
- The Frames window logs each device once: `Android connected (192.168.1.40)`, or `Refused 192.168.1.77: wrong or missing pairing code`. No line at all means the phone never reached the PC (Wi-Fi or firewall).
- The pairing code is kept in `data\frames.db`; paired phones stay paired across restarts. Start with `--local` to turn phone access off.

## Privacy and data

- This PC opens Frames without a code, and only through `localhost` (blocks DNS rebinding). Other devices on the network must present the pairing code from the QR code; without it every request is refused. Pages of other sites can link to Frames but not load or frame anything from it, and state changes need Frames' own origin, the page's token or the pairing code in a header (blocks cross-site requests).
- Traffic on the home network is plain HTTP: use phone access only on networks you trust, or `--local` elsewhere.
- Everything Frames creates (index, thumbnails, AI index, settings) lives in the `data\` folder. Delete it to start over; your photos are not affected.
- Your photos change only when you edit, move, archive or delete them in Frames.
  - Archiving only marks a file; it stays where it is.
  - Deleted files go to the Bin (`data\trash`) until you empty it.
- Internet is used only during setup (tools, models, place data). Maps use Frames' built-in offline basemap.

## How it works

```
Browser (Gallery web app)     Frames for Android
        │  Immich-compatible /api on :7310 (phones: pairing code)
Node.js server (standalone/)
        ├─ SQLite index (node:sqlite)      data\frames.db
        ├─ exiftool                        metadata read/write
        ├─ ffmpeg                          thumbnails, HLS video for the app
        ├─ OpenStreetMap boundaries        offline place names and basemap
        └─ lens/ (Python, optional)        faces and image search on CPU
```

| Path                                    | What                                                                                                 |
| --------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| `standalone/`                           | Local backend: HTTP server, indexer, Immich API (`lib/immich/`), previews, places and map, AI bridge |
| `gallery/`                              | Gallery's web app (SvelteKit), SDK and translations, vendored by `standalone/sync-gallery.mjs`       |
| `standalone/gallery-files/`             | Frames' additions to the web app, applied with `standalone/gallery-overlay.mjs`                      |
| `lens/`                                 | Python AI service (faces, image search), run locally by Frames                                       |
| `frames.cmd`                            | Windows launcher                                                                                     |
| `android-app/`                          | Frames for Android (Flutter): browse the PC library from a phone                                     |
| `tools/`, `data/`, `gallery/web/build/` | Created by setup and first run; not in git                                                           |

## Development

Use the portable Node in `tools\node` (Node 24).

```powershell
node standalone\build-gallery.mjs              # rebuild the web app -> gallery\web\build (frames.cmd does this after a pull)
node gallery\node_modules\.pnpm\prettier@3.9.10\node_modules\prettier\bin\prettier.cjs --write standalone   # format

node standalone\test-all.mjs                   # all self-checks: standalone\test.mjs and standalone\*-test.mjs
node standalone\map-test.mjs                   # or one at a time
```

The server loads its code at start, so restart it after backend changes. See [AGENTS.md](AGENTS.md) for architecture notes and conventions, and [PRODUCT.md](PRODUCT.md) for product context.

## Troubleshooting

| Symptom                                 | Fix                                                                                                                                                                                                                                                      |
| --------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Setup stopped or a download failed      | Check your internet connection and run `frames.cmd` again; it continues where it stopped. Details are in `tools\install.log`.                                                                                                                            |
| `Frames is already running`             | Another Frames window is open; the new window shows its links and QR code and changes nothing. To run a second copy alongside it, set a different `PORT` and `FRAMES_DATA` (otherwise both share one index).                                             |
| `Port 7310 is used by another program`  | Start Frames on another port: `set PORT=7311 & frames.cmd`.                                                                                                                                                                                              |
| Phone says it can't reach Frames        | Same Wi-Fi as the PC? Make the Wi-Fi a Private network and allow Node.js on private networks in Windows Firewall. Guest Wi-Fi often blocks devices from seeing each other. If the Frames window shows no line for the phone, its requests never arrived. |
| Phone says wrong pairing code           | Scan the QR code again; the code is shown in the Frames window.                                                                                                                                                                                          |
| No thumbnails, or videos don't play     | `tools\ffmpeg` is missing: run `frames.cmd` again while online to fetch it.                                                                                                                                                                              |
| People and search missing from the menu | The AI setup did not finish: restart `frames.cmd` while online and it retries.                                                                                                                                                                           |
| Places stay empty                       | The place data is missing: run `frames.cmd` again while online to fetch it.                                                                                                                                                                              |

More in [SETUP.md](SETUP.md#troubleshooting).

## License and credits

Frames is licensed under AGPL-3.0; see [COPYING](COPYING).

- Based on [Memories](https://github.com/pulsejet/memories) by Varun Patil and contributors.
- The web interface is Gallery, a fork of [Immich](https://github.com/immich-app/immich) (AGPL-3.0).
- `lens/` is derived from Memories Lens (Apache-2.0; see [lens/LICENSE](lens/LICENSE)).
- Uses [exiftool](https://exiftool.org), [ffmpeg](https://ffmpeg.org) and place data from [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors.
