# Frames setup

## Quick start (Windows)

Double-click `frames.cmd`, or run `.\frames.cmd` in a terminal. On the first run it installs everything Frames needs, showing live progress for each download:

1. **Node.js runtime:** a portable Node 24 in `tools\node`, checksum-verified.
2. **Portable tools:** exiftool, ffmpeg and place data.
3. **Web interface:** installs the UI libraries and builds the app.
4. **AI engine and models:** Python, CPU-only PyTorch, and the face and search models (about 4.5 GB).
5. **Your photo folder:** it asks which folder to use. Pick your Pictures folder with its number, choose _Browse…_ for a Windows folder window, or drag the folder into the window and press Enter. Esc clears what you typed; Ctrl+C quits.

Everything is stored inside the Frames folder. A step that finished is not repeated, so if setup stops (for example because the internet dropped), press R in the window, or start `frames.cmd` again, to continue. After an update (`git pull`), the next start rebuilds the web interface; if the rebuild fails, the previous interface keeps working and the rebuild is retried on the next start. If only the AI step fails, Frames starts anyway and retries that step on the next start. The full log is in `tools\install.log`.

The rest of this document describes the same steps done by hand. The steps are written for a coding agent working in a terminal, but a person can follow them too. Run every command from the repository root unless a step says otherwise.

## What you end up with

- `tools\` holds downloaded, portable tools: Node.js 24, exiftool, ffmpeg, place data, and optionally Python with the AI models.
- `gallery\web\build\` holds the built web interface; `gallery\node_modules\` the packages it is built from.
- `data\` is created on the first run. It holds the index, thumbnails, AI index and settings.
- Frames is served at `http://localhost:7310` and opens in the browser.
- Phones on the same Wi-Fi can open it too: scan the QR code in the Frames window (see README, _On your phone_). `--local` turns this off.

None of these folders are in git, so a fresh clone only contains source code.

## Requirements

- **System:** Windows 10 or 11, x64. These steps use PowerShell. For other systems, see "Linux / macOS" at the end.
- **Git**, to clone the repository.
- **Internet, during setup only.** Frames runs offline afterwards, maps included.
- **Disk space:**

  | Part                            | Size         |
  | ------------------------------- | ------------ |
  | Tools and place data            | about 400 MB |
  | `gallery\node_modules`          | about 600 MB |
  | AI models and Python (optional) | about 4.5 GB |

  `data\` then grows with the library, roughly 100–200 KB per photo for thumbnails, plus the place index.

## 1. Clone

```powershell
git clone <repository-url> frames
cd frames
```

## 2. Get a Node.js to run the setup script

The setup script needs Node.js 22 or newer to run. Check what is installed:

```powershell
node -v
```

If this prints `v22.x` or higher, go to step 3.

Otherwise, download a portable Node 24 into `tools\node` and verify it against the official checksum:

```powershell
$v = (Invoke-RestMethod https://nodejs.org/dist/index.json | Where-Object { $_.version -like 'v24.*' -and $_.lts } | Select-Object -First 1).version
$zip = "node-$v-win-x64.zip"
New-Item -ItemType Directory -Force tools | Out-Null
Invoke-WebRequest "https://nodejs.org/dist/$v/$zip" -OutFile "tools\$zip"
$expected = ((Invoke-WebRequest "https://nodejs.org/dist/$v/SHASUMS256.txt").Content -split "`n" | Where-Object { $_ -like "*$zip" }).Split(' ')[0]
if ((Get-FileHash "tools\$zip" -Algorithm SHA256).Hash -ne $expected.ToUpper()) { throw 'Node checksum mismatch' }
Expand-Archive "tools\$zip" tools; Rename-Item "tools\node-$v-win-x64" node; Remove-Item "tools\$zip"
$env:PATH = "$PWD\tools\node;$env:PATH"
node -v
```

## 3. Download the portable tools

```powershell
node standalone\setup.mjs
```

This downloads the following into `tools\`. It verifies each download against its publisher's checksum and skips anything already present:

- `tools\node`: portable Node.js 24 LTS. Frames and the build use this one.
- `tools\exiftool`: exiftool 13.63, which reads and writes photo metadata.
- `tools\ffmpeg`: the gyan.dev "essentials" build, used for thumbnails and video.
- `tools\places\planet_postgres.zip`: OpenStreetMap place boundaries, about 108 MB, used for place names.

The last line printed should be `Tools ready in ...\tools`.

From now on, use the portable Node for everything. Put it first on `PATH` in this terminal:

```powershell
$env:PATH = "$PWD\tools\node;$env:PATH"
node -v   # must print v24.x
```

## 4. Build the web interface

```powershell
node standalone\build-gallery.mjs
```

- It installs the exact package versions from `gallery\pnpm-lock.yaml` with pnpm (through the corepack that ships with Node), then builds Gallery's web app into `gallery\web\build`. The first run needs internet and takes a few minutes; later builds reuse the installed packages and work offline.
- `frames.cmd` runs it by itself when the build is missing or older than its sources, for example after a `git pull`.

Check the result:

```powershell
Test-Path gallery\web\build\index.html   # True
```

## 5. Optional: people, explore and smart search

```powershell
node standalone\setup-ai.mjs
```

This step is safe to re-run; it skips what is already installed. It sets up three things:

- **Python:** a portable Python 3.12 in `tools\python`.
- **AI packages:** CPU-only PyTorch and the packages listed in `lens\pyproject.toml`.
- **Models:** the pinned models in `tools\models`.

It downloads several GB and can take 10–30 minutes. When it finishes, it writes `tools\python\.frames-ai-ready` and prints `AI features are ready`.

Without this step, Frames works normally, but People, Explore and description search are unavailable.

## 6. Verify

Run the self-checks. Each must print `ok`:

```powershell
node standalone\test.mjs
node standalone\map-test.mjs
node standalone\media-test.mjs
node standalone\ai-test.mjs
node standalone\lan-test.mjs
node standalone\ui-test.mjs
Get-ChildItem standalone\immich-*-test.mjs | ForEach-Object { node $_.FullName }   # the Immich API
```

## 7. Run Frames

```powershell
.\frames.cmd --dir "D:\Photos"
```

- **`--dir`:** the photo folder. Frames remembers it in `data\config.json`. If you leave it out on the first run, Frames asks for it.
- **First start:** the window shows a live card: the links, the pairing code and QR code for phones, library and AI progress. Then Frames opens the browser.
- **Indexing:** it runs in the background, and the status pill at the top of the page shows its progress. You can browse while it runs.
- **Keys:** O opens Frames, Q shows the QR code, R rescans, F opens the photo folder, ? shows help.
- **Stopping:** press Ctrl+C in the Frames window, at any point (also during setup or at the folder question). Frames stops, AI engine included, and the window closes.
- **One at a time:** starting Frames again while it runs opens the browser and shows the running Frames; it changes nothing.

For an agent or a headless check, start without opening a browser, then poll the status endpoint until `phase` is `idle`. Give Frames its own hidden console (`-WindowStyle Hidden`) or redirect its output: in a shared console it takes the keyboard (raw input, single keys) and draws its card over the caller's prompt. With output redirected it prints plain lines.

```powershell
Start-Process -WindowStyle Hidden tools\node\node.exe -ArgumentList 'standalone\server.mjs','--no-open','--dir','D:\Photos'
Invoke-RestMethod http://localhost:7310/api/frames/status
```

The status response has these fields:

- `phase`: `scanning`, `indexing` or `idle`
- `found`, `done`, `total`: progress counts
- `count`: number of indexed items
- `ai`: AI progress (`state`, `queued`, `people`, …)

### Options

| Option                             | Effect                                                                                                                                                                                                                                                                               |
| ---------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `--dir <folder>`                   | Photo folder to use, saved for next time. Switching to another library starts a fresh index (in a console, Frames asks first when albums, tags or favorites would be emptied); the same library under another drive letter or spelling keeps everything. The Bin is kept either way. |
| `--no-open`                        | Do not open the browser.                                                                                                                                                                                                                                                             |
| `--local`                          | Only this PC can open Frames (no phone access).                                                                                                                                                                                                                                      |
| `--help`                           | Show the options, settings and where data and logs are.                                                                                                                                                                                                                              |
| `PORT` environment variable        | Use a port other than 7310.                                                                                                                                                                                                                                                          |
| `FRAMES_DATA` environment variable | Keep the data folder somewhere other than `data\`.                                                                                                                                                                                                                                   |
| `FRAMES_SKIP_SETUP=1`              | Skip the setup steps, for checks while the sources are being edited.                                                                                                                                                                                                                 |

## Where things are stored

| Location           | Contents                                                                         |
| ------------------ | -------------------------------------------------------------------------------- |
| `data\frames.db`   | SQLite index: files, metadata, albums, tags, favorites, places, people, settings |
| `data\previews\`   | Thumbnails and previews                                                          |
| `data\lens\`       | AI search and face index                                                         |
| `data\vod\`        | Video transcoding cache (temporary)                                              |
| `data\config.json` | The chosen photo folder                                                          |
| `data\trash\`      | Deleted photos (the Bin) until it is emptied                                     |
| `data\exports\`    | Metadata exports (Settings → Backup and restore)                                 |

To start over, stop Frames and delete `data\`. Your photos are not affected.

## Package for another PC (optional)

After steps 3–5:

```powershell
node standalone\package.mjs --zip
```

This writes a self-contained `dist\Frames` folder and `dist\Frames.zip`. Copy it to the other PC and double-click `frames.cmd`; nothing needs to be installed there.

## Troubleshooting

| Symptom                                 | Fix                                                                                                                                                                                                            |
| --------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `The web interface is not built yet`    | Run step 4.                                                                                                                                                                                                    |
| `Frames is already running`             | Use the open Frames window, or http://localhost:7310. To run a second copy at the same time, set a different `PORT` and `FRAMES_DATA` (otherwise both share one index).                                        |
| `Port 7310 is used by another program`  | Start Frames on another port: `set PORT=7311 & frames.cmd`.                                                                                                                                                    |
| No thumbnails, or videos don't play     | `tools\ffmpeg` is missing. Re-run step 3.                                                                                                                                                                      |
| People and search missing from the menu | The AI setup is incomplete. Re-run step 5, then restart Frames.                                                                                                                                                |
| Places stay empty                       | The place data could not be downloaded. Re-run step 3 while online.                                                                                                                                            |
| The page looks outdated after an update | Start Frames with `frames.cmd`: it rebuilds the web interface when its sources are newer than the build (`node standalone\build-gallery.mjs` does the same by hand). The server loads its code when it starts. |

## Linux / macOS (not packaged)

1. Install Node.js 24, exiftool and ffmpeg with your package manager.
2. Run steps 4 and 6.
3. Start Frames with `node standalone/server.mjs --dir ~/Pictures`.

`setup.mjs` and `setup-ai.mjs` only handle Windows.
