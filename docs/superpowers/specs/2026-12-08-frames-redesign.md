# Frames redesign: one visual language for web and Android

## Intent

- Deep redesign of both UIs (web `gallery/web`, Android `android-app/lib`) into one product called Frames. The user chose this over keeping Gallery's look re-syncable.
- Keep everything the apps already do: product facts, content, routes, behaviour, native affordances. Only the look changes. The current Gallery/Google-blue look is evidence of what works, not a target.
- Mode: Operate (library app) on every surface. In the viewer and memories the mode is Experience: the photo leads and the chrome disappears.

## Concept: "Mat board"

A photo library is prints on a mat. The chrome is the mat: warm, quiet paper in light, warm graphite in dark. The photos are the only saturated thing on screen. One ink accent (indigo-violet, taken from the Frames logo) marks focus, selection and the current place. No blue Google chrome, no cool grays, no gradients or glass in the chrome.

Three rules decide close calls:

1. **Neutral chrome, saturated photos.** Chrome never uses saturated colour except the one accent, and the accent only marks state (current, selected, focused, primary action). It is never decoration.
2. **Tone over line over shadow.** Separate areas with surface tone first, a 1px outline second, and a shadow only for things that float (menus, dialogs, snackbars, the selection bar).
3. **One family.** Parkinsans everywhere, on both platforms. Hierarchy comes from size and weight, not from a second typeface.

## Hard constraints (apply to every implementer)

- No new dependencies. Do not edit `package.json`, `pnpm-lock.yaml`, `package-lock.json`, `pubspec.yaml` or `pubspec.lock`. Use only what is already installed:
  - Web: Tailwind 4, `@immich/ui`, `bits-ui`, `tailwind-variants`, `tailwind-merge`, `@mdi/js`, `svelte-maplibre`, and the fonts in `src/lib/assets/fonts/` (Parkinsans, GoogleSans, GoogleSansCode).
  - Android: Flutter `material` (Material 3, `Icons`), `flutter_map`, plus the bundled `fonts/Parkinsans.ttf`.
- `@fontsource-variable/dm-sans` and `bricolage-grotesque` stay in `package.json` (removing them would change the lockfile). The theme just stops importing them.
- The redesign is presentation only. It changes no HTTP routes, DB, kv or config keys, and no `SharedPreferences` keys (`Settings.theme` and the rest stay as they are). A plain `git pull` plus `frames.cmd` rebuilds the web UI offline from the installed `gallery/node_modules`.
- Keep the `data-testid`s, ids (`#sidebar`, `#dashboard-navbar`) and ARIA labels that specs and theme selectors rely on. When you rename one, update its specs in the same change.

## Tokens

### Colour: light

| Role                   | Token name               | Hex                   | Used for                                                             |
| ---------------------- | ------------------------ | --------------------- | -------------------------------------------------------------------- |
| chrome                 | `chrome`                 | `#F3F1ED`             | page background, navbar, sidebar (the mat)                           |
| surface                | `surface`                | `#FDFCFA`             | content panel, sheets, dialogs                                       |
| surface-container      | `surface-container`      | `#EAE7E2`             | hover fills, cards and grouped lists on chrome, inputs               |
| surface-container-high | `surface-container-high` | `#D9D4CD`             | pressed fills, skeletons                                             |
| outline-variant        | `outline-variant`        | `#D9D4CD`             | dividers, card borders (decorative, under 3:1 on purpose)            |
| outline                | `outline`                | `#8A847C`             | input borders, checkbox and radio rings (UI 3:1)                     |
| on-surface             | `on-surface`             | `#1C1B19`             | body text, icons                                                     |
| on-surface-variant     | `on-surface-variant`     | `#57534D`             | secondary text, inactive icons                                       |
| primary                | `primary`                | `#4A44C6`             | primary buttons, links, focus ring, selection ring, active indicator |
| on-primary             | `on-primary`             | `#FFFFFF`             | text and icons on primary                                            |
| primary-container      | `primary-container`      | `#E4E1FF`             | active nav pill, selected chip, tonal button                         |
| on-primary-container   | `on-primary-container`   | `#1A1466`             | text and icons on primary-container                                  |
| error                  | `error`                  | `#B3261E`             | destructive actions, error text                                      |
| error-container / on-  |                          | `#F9DEDC` / `#410E0B` | error banners                                                        |
| success                | `success`                | `#1E6B3A`             | "Indexed", done states                                               |
| warning                | `warning`                | `#8A5300`             | "Offline", partial states                                            |
| scrim                  | `scrim`                  | `#000000` at 32%      | behind modals; viewer overlays use their own gradient (below)        |

### Colour: dark

| Role                    | Hex                               | Notes                                                                            |
| ----------------------- | --------------------------------- | -------------------------------------------------------------------------------- |
| chrome                  | `#1B1A18`                         | lighter than surface, so the content panel reads as recessed and the photos glow |
| surface                 | `#121110`                         | content panel                                                                    |
| surface-container       | `#22201E`                         |                                                                                  |
| surface-container-high  | `#2A2825`                         |                                                                                  |
| outline-variant         | `#3A3733`                         |                                                                                  |
| outline                 | `#8F8981`                         |                                                                                  |
| on-surface              | `#ECE9E4`                         |                                                                                  |
| on-surface-variant      | `#B4AEA6`                         |                                                                                  |
| primary                 | `#C3C0FF`                         |                                                                                  |
| on-primary              | `#221C8A`                         |                                                                                  |
| primary-container       | `#3A34B0`                         |                                                                                  |
| on-primary-container    | `#E4E1FF`                         | never put on-surface-variant text on this (4.15:1)                               |
| error / container / on- | `#F2B8B5` / `#8C1D18` / `#F9DEDC` |                                                                                  |
| success                 | `#8FD6A3`                         |                                                                                  |
| warning                 | `#F5C16C`                         |                                                                                  |

The viewer is always `#000000` with white controls in both themes.

### Contrast (WCAG 2.x, measured with `gallery/web/src/lib/styles/contrast.ts`'s formula)

| Pair                                                                    | Light | Dark  | Needs  |
| ----------------------------------------------------------------------- | ----- | ----- | ------ |
| on-surface / surface                                                    | 16.79 | 15.58 | 4.5    |
| on-surface / chrome                                                     | 15.26 | 14.36 | 4.5    |
| on-surface-variant / surface                                            | 7.45  | 8.57  | 4.5    |
| on-surface-variant / chrome                                             | 6.77  | 7.91  | 4.5    |
| on-surface-variant / surface-container                                  | 6.19  | 6.68  | 4.5    |
| primary / surface (links, focus)                                        | 6.98  | 11.05 | 4.5    |
| primary / chrome                                                        | 6.35  | 10.19 | 3 (UI) |
| on-primary / primary                                                    | 7.16  | 7.68  | 4.5    |
| on-primary-container / primary-container                                | 12.36 | 7.19  | 4.5    |
| outline / surface                                                       | 3.61  | 5.45  | 3 (UI) |
| outline / chrome                                                        | 3.28  | 5.02  | 3 (UI) |
| error / surface                                                         | 6.37  | 11.05 | 4.5    |
| on-error-container / error-container                                    | 12.77 | 7.17  | 4.5    |
| success / surface                                                       | 6.36  | 11.06 | 4.5    |
| warning / surface                                                       | 6.17  | 11.43 | 4.5    |
| white / viewer scrim at text (black 55% over a white photo = `#737373`) | 4.74  |       | 4.5    |

### Typography: Parkinsans (variable, wght 300–800)

Web px = Android sp. Fixed sizes, no fluid type (this is app UI).

| Style    | Size / line | Weight | Tracking | Web utility   | Flutter `TextTheme`              | Use                                              |
| -------- | ----------- | ------ | -------- | ------------- | -------------------------------- | ------------------------------------------------ |
| display  | 36 / 44     | 600    | -0.02em  | `text-4xl`    | `displaySmall`                   | empty-state headline, memory title in the viewer |
| headline | 28 / 36     | 600    | -0.015em | `text-3xl`    | `headlineMedium`                 | page title (Albums, People, Settings)            |
| title-lg | 22 / 28     | 600    | -0.01em  | `text-2xl`    | `titleLarge`                     | year header, section header, sheet title         |
| title    | 18 / 24     | 600    | 0        | `text-lg`     | `titleMedium`                    | month or day group header, card title            |
| title-sm | 15 / 20     | 600    | 0        | `text-[15px]` | `titleSmall`                     | list row primary, settings group label           |
| body     | 15 / 22     | 400    | 0        | `text-[15px]` | `bodyLarge`, `bodyMedium`        | paragraphs, descriptions                         |
| body-sm  | 13 / 18     | 400    | 0.005em  | `text-[13px]` | `bodySmall`                      | secondary row text, counts, metadata             |
| label    | 14 / 20     | 500    | 0.005em  | `text-sm`     | `labelLarge`                     | buttons, nav labels, chips                       |
| caption  | 12 / 16     | 500    | 0.02em   | `text-xs`     | `labelMedium`, `labelSmall` (11) | thumbnail overlays (duration), badges            |

- Weights are 400, 500 and 600 only. 700+ is reserved for the "Frames" wordmark.
- Numbers in counts, durations and the scrubber use `font-variant-numeric: tabular-nums` (Flutter: `FontFeature.tabularFigures()`).
- Monospace (paths, EXIF raw values) is `GoogleSansCode` on web and `monospace` on Android.
- Sentence case everywhere. No all-caps labels.

### Spacing

4px base. Steps: 2, 4, 8, 12, 16, 24, 32, 48, 64. Web uses Tailwind's default `--spacing` (0.25rem), so the steps are `0.5 1 2 3 4 6 8 12 16`; Android uses the same numbers as logical pixels.

- Thumbnail gutter: 2px web, 2dp Android, in rows and between rows.
- Content panel padding: 24px desktop, 16px under 850px. Android page padding: 16dp.
- Group header: 32px above (24 on Android), 12px below.
- Lists: 56px rows with one line, 72px with two. 16px leading inset.

### Radius

| Token | px   | Use                                                                |
| ----- | ---- | ------------------------------------------------------------------ |
| none  | 0    | timeline thumbnails at rest, viewer                                |
| sm    | 6    | small inputs, tags, temporal picker chips                          |
| md    | 10   | menu items, buttons that are not pills                             |
| lg    | 12   | album and place covers, cards, menus, a selected thumbnail (inset) |
| xl    | 16   | content panel, sheets (top corners), memory cards                  |
| 2xl   | 24   | dialogs                                                            |
| full  | 9999 | search field, nav pills, chips, FABs, faces (circles)              |

Radius shrinks with element size; never put `xl` or larger on anything under 48px tall.

### Elevation

Flat by default. Only things that float get a shadow, from two levels:

- `float-1` (menus, popovers, tooltips, snackbars): `0 2px 6px rgb(28 27 25 / 0.12), 0 1px 2px rgb(28 27 25 / 0.08)`
- `float-2` (dialogs, selection toolbar, open overlay sidebar): `0 12px 32px rgb(28 27 25 / 0.18)`
- Dark mode uses the same shadows plus one step lighter surface (surface-container) for floating things, because shadows barely show on dark.
- Flutter: `elevation` 0 on app bars, cards and nav bars (`scrolledUnderElevation: 0`, `surfaceTintColor: transparent`). Menus use 3, dialogs 6, with `shadowColor: Colors.black`.

### Motion

Keep the web motion system that already exists (`src/lib/gallery/motion/motion.css` + `tokens.ts`) and give Android the same values:

| Token         | Value                             | Use                                       |
| ------------- | --------------------------------- | ----------------------------------------- |
| instant       | 90ms                              | hover, press, checkbox                    |
| quick         | 160ms                             | small reveals, chip toggle, icon swap     |
| base          | 240ms                             | page fade-through, sheet and panel open   |
| slow          | 400ms                             | viewer open and close, memory transitions |
| ease-standard | `cubic-bezier(0.2, 0, 0, 1)`      | default                                   |
| ease-exit     | `cubic-bezier(0.3, 0, 0.8, 0.15)` | leaving elements                          |

- Android `motion.dart`: `durShort` becomes 160, `durMedium` 240, `durLong` 400, and `emphasized` becomes `Cubic(0.2, 0, 0, 1)`. Inline literals (home tab fade 260ms, AnimatedSize 250ms, app switcher 450ms) move onto these constants.
- Animate opacity and transform only, never layout, in scrolling grids.
- The thumbnail to viewer move is the one signature transition: a shared-element zoom (web: the existing `viewer-zoom.ts`; Android: `Hero`).
- Reduced motion: web honours `prefers-reduced-motion` (motion.css already does; new rules must too). Android checks `MediaQuery.disableAnimationsOf(context)` and uses `Duration.zero` and plain fades.

### Iconography

- Web uses `@mdi/js` (already used across `@immich/ui`). Android uses Material `Icons`. Both draw from the Material Design metaphor set, so one table keeps them aligned.
- Outlined when inactive, filled when active or selected (nav, favourite, check). Never mix the rounded and sharp variants: Android uses the default `Icons.*_outlined` and filled ones. The 8 existing `*_rounded` uses (stars) move to plain `Icons.star` / `Icons.star_border`.
- Sizes: 24 for navigation and toolbars, 20 inside dense rows and chips, 16 for inline metadata. Touch target is at least 40px on web and 48dp on Android, whatever the glyph size.
- Colour: on-surface-variant at rest, on-surface on hover, primary or on-primary-container when active. Never colour icons for decoration.

| Concept              | Web (`@mdi/js`)                         | Android (`Icons`)                          |
| -------------------- | --------------------------------------- | ------------------------------------------ |
| Photos               | `mdiImageOutline` / `mdiImage`          | `photo_outlined` / `photo`                 |
| Explore / Search     | `mdiMagnify`                            | `search`                                   |
| Collections / Albums | `mdiImageMultipleOutline`               | `photo_library_outlined` / `photo_library` |
| Album                | `mdiImageAlbum`                         | `photo_album_outlined`                     |
| People               | `mdiAccountOutline`                     | `face_outlined`                            |
| Places / Map         | `mdiMapMarkerOutline` / `mdiMapOutline` | `place_outlined` / `map_outlined`          |
| Tags                 | `mdiTagOutline`                         | `sell_outlined`                            |
| Folders              | `mdiFolderOutline`                      | `folder_outlined`                          |
| Favourite            | `mdiHeartOutline` / `mdiHeart`          | `favorite_border` / `favorite`             |
| Archive              | `mdiArchiveArrowDownOutline`            | `archive_outlined`                         |
| Trash                | `mdiTrashCanOutline`                    | `delete_outline`                           |
| Info                 | `mdiInformationOutline`                 | `info_outline`                             |
| Settings             | `mdiCogOutline`                         | `settings_outlined`                        |

Favourite is a heart on both platforms. Stars stay only for ratings.

## Where tokens live

### Web (`gallery/web`)

- All colour values go in `src/styles/gallery-theme.css`, in the existing `:root, .light { }` and `.dark { }` blocks. `theme-tokens.ts` and `gallery-theme.spec.ts` parse exactly those two blocks, so keep the selectors.
- Map the roles onto the variables `@immich/ui` already reads, so its components follow without being forked:
  - `--immich-ui-light` = surface, `--immich-ui-dark` = on-surface, `--immich-ui-muted` = on-surface-variant, `--immich-ui-gray` = surface-container, `--immich-ui-default-border` = outline-variant.
  - Primary ramp, light: 50 `#F1F0FF`, 100 `#E4E1FF`, 200 `#C9C4FF`, 300 `#A8A2F7`, 400 `#7F78E6`, 500 `#4A44C6` (fill), 600 `#3F39B4` (focus, links; 8.34:1 on surface), 700 `#342EA0`, 800 `#29248A`, 900 `#1F1A72`, 950 `#1A1466`.
  - Primary ramp, dark (inverted, as now): 50 `#1A1466`, 100 `#3A34B0`, 200 `#5650D4`, 300 `#7A73E3`, 400 `#9E98F5`, 500 `#C3C0FF`, 600 `#CFCCFF`, 700 `#DAD8FF`, 800 `#E4E1FF`, 900 `#EEEDFF`, 950 `#F7F6FF`.
  - Legacy rgb triplets (mode-agnostic, in the light block): `--immich-primary: 74 68 198`, `--immich-dark-primary: 195 192 255`, `--immich-bg: 243 241 237`, `--immich-fg: 28 27 25`, `--immich-dark-bg: 18 17 16`, `--immich-dark-fg: 236 233 228`, `--immich-dark-gray: 42 40 37`.
  - `--gallery-chrome`: keep the name (selectors already use it), with the new chrome values.
  - Add only: `--gallery-outline` (outline), `--gallery-surface-container-high`, `--gallery-success`, `--gallery-warning`, `--gallery-float-1`, `--gallery-float-2`.
- In `@theme` in the same file:
  - Warm gray ramp in place of the cool one: 50 `#FAF9F7`, 100 `#F3F1ED`, 200 `#EAE7E2`, 300 `#D9D4CD`, 400 `#B5AFA7`, 500 `#8F8981`, 600 `#57534D`, 700 `#3A3733`, 800 `#2A2825`, 900 `#1B1A18`, 950 `#121110`. Keep the light-only override block, with 400 → `#6F6A63` (5.23:1) and 500 → `#57534D`.
  - Radii: `--radius-sm: 6px; --radius-md: 10px; --radius-lg: 12px; --radius-xl: 16px; --radius-2xl: 24px; --radius-3xl: 28px`.
  - Shadows: `--shadow-sm` = hairline `0 1px 2px rgb(28 27 25 / 0.06)`, `--shadow-md` = float-1, `--shadow-lg` = float-2.
  - Fonts: `--font-sans: 'Parkinsans', ui-sans-serif, system-ui, sans-serif; --font-display: var(--font-sans)`. Delete the two `@fontsource-variable` imports. The `@font-face` for Parkinsans already exists in `app.css`. Update `gallery-theme.spec.ts`: it asserts the DM Sans imports, so it must assert Parkinsans instead.
  - Drop the `h1–h4` letter-spacing rule in favour of the tracking in the type table.
- `app.css` stays an import shell. `reskin-scope.mjs` describes the old reskin-only scope; a deep redesign edits components too, which that guard was never meant to cover. Leave it alone; it is not wired to any diff check.
- Component edits go in Svelte classes using the Tailwind tokens (`bg-light`, `text-dark`, `text-muted`, `bg-subtle`, `text-primary`, gray ramp). No raw hex in components.

### Android (`android-app/lib`)

- `main.dart` `_theme(Brightness b)` builds an explicit `ColorScheme(...)` instead of `ColorScheme.fromSeed(0xFF1A73E8)`. Put the hex values in one `const` map per brightness, in `main.dart`:
  - `surface` = surface, `surfaceContainerLowest` = surface, `surfaceContainerLow` = chrome, `surfaceContainer` = chrome, `surfaceContainerHigh` = surface-container, `surfaceContainerHighest` = surface-container-high, `onSurface`, `onSurfaceVariant`, `outline`, `outlineVariant`, `primary`, `onPrimary`, `primaryContainer`, `onPrimaryContainer`, `secondary` = primary, `secondaryContainer` = primary-container, `onSecondaryContainer` = on-primary-container, `tertiary` = primary, `error`, `onError`, `errorContainer`, `onErrorContainer`, `scrim` = black, `surfaceTint` = transparent, `inverseSurface` = on-surface, `onInverseSurface` = surface, `inversePrimary` = the other mode's primary.
  - Success and warning: a small `ThemeExtension<FramesColors>` in `main.dart` with `success` and `warning`. That is the only extension.
- Typography: keep the existing `weighted()` helper (it is needed for the variable wght axis), but build each style from the type table with explicit `fontSize`, `height` (line / size), `letterSpacing` (em × size) and weight.
- Component themes in the same `ThemeData`: `appBarTheme` (bg surface, `scrolledUnderElevation: 0`, title = headline at 22/600 on root pages and titleLarge on pushed pages), `navigationBarTheme` (bg chrome, indicator primary-container, height 72, labels label style, `labelBehavior: alwaysShow`), `cardTheme` (elevation 0, surface-container, radius 12), `chipTheme` (radius full, outline-variant border, selected primary-container), `dialogTheme` (radius 24, surface), `bottomSheetTheme` (surface, top radius 16, drag handle on), `snackBarTheme` (floating, inverse surface, radius 10), `listTileTheme` (16 inset, minVerticalPadding 8), `inputDecorationTheme` (filled surface-container, radius full for search and 10 for fields, focus border primary 2px), `filledButtonTheme` / `outlinedButtonTheme` / `textButtonTheme` (height 40, radius full, label style), `progressIndicatorTheme` (primary on surface-container-high), `tooltipTheme` (inverse surface, radius 6), `iconTheme` (on-surface-variant, 24).
- Motion constants in `motion.dart` as in Motion above.
- No raw `Color(0x…)` in screens, except the logo painter in `connect.dart` (`FramesLogo`), which is the brand mark and keeps its gradient.

## Surfaces

### Shared patterns (both platforms)

- **Thumbnails**: square-cropped in grids (justified rows on web keep their aspect), 0 radius at rest, no border. Hover (web): a gradient scrim at the top (black 40% → 0) shows the check circle. Selected: the image insets 8px (scale 0.88) into a 12px radius, the tile background goes to primary-container, and a filled `check_circle` in primary sits top-left on a white disc. Videos show the duration in caption style on a black 55% pill, bottom-right. Live photos and panoramas show a 16px icon in the same pill.
- **Group headers**: title style, on-surface. The date reads "Mon, 3 Mar 2025" (locale-formatted); the place, when known, follows in body-sm on-surface-variant. The select-all check appears on hover or focus (web) and in selection mode (Android).
- **Covers** (albums, places, tags, folders): 12px radius, 1:1, title-sm below, body-sm count below that. Faces: circular, name in title-sm centred below, "Add a name" in on-surface-variant when unnamed.
- **Empty states**: centred in the panel, max width 360px. One display or title-lg line, one body sentence in on-surface-variant that says how to fill the view (for example "Copy photos into your library folder, then rescan."), one tonal button when there is an action. Reuse the existing illustration if the component has one, recoloured to on-surface-variant; draw no new art. Never mention upload, accounts or sharing.
- **Loading**: skeleton blocks in surface-container that pulse between surface-container and surface-container-high at 1.2s (off with reduced motion). Spinners only for actions that block (saving, moving).
- **Index status** (web `FramesStatus.svelte`, Android `IndexChip`): a pill chip in surface-container with a 16px progress ring in primary and "Indexing 12,340 / 48,000" in label style; success colour and "Up to date" when done, then it collapses to its icon after 4s. Honest and never modal.
- **Selection bar**: replaces the top bar while selecting. Surface with float-2, a close button, "3 selected" in title style, then actions as icon buttons with tooltips: favourite, add to album, archive, download, delete, then overflow.
- **Destructive confirmation**: a dialog with an error-coloured primary action labelled with the verb ("Move to bin"), never "OK".

### Web

- **App shell**: chrome everywhere (body, navbar, sidebar), with the content in one surface panel, 16px radius, 8px chrome gutter at the bottom and end (as now). Drop the panel's top-left rounding when the sidebar is a rail, so the panel and sidebar meet on a straight line. The asset viewer, map and shared full-bleed pages have no panel.
- **Top bar** (`#dashboard-navbar`, 64px): the Frames logo and wordmark (title-lg, weight 700) over the sidebar column; a centred search field, 48px tall, full radius, surface-container fill, max width 720px, magnifier 24px in on-surface-variant, placeholder "Search your photos" in on-surface-variant; then on the right the index status chip, theme toggle and settings. No avatar or user menu (single user, nothing to sign out of). On focus the field fills with surface and gets a 2px primary ring.
- **Sidebar** (256px, rail 80px under 1280px, overlay under 850px): destinations in three groups, with a title-sm on-surface-variant label above groups two and three:
  1. Photos, Explore, Map
  2. Library: Albums, People, Places, Tags, Folders, Videos
  3. Favourites, Archive, Locked, Bin
     Utilities sit at the bottom, then storage and index info in body-sm. Items are 44px pills, full radius, 12px inset from the sidebar edge, icon 24 + label. Active: primary-container fill, on-primary-container label and filled icon. Hover: surface-container. Hide Sharing, Partners, Shared links, Spaces, Workflows, Buy and Import, as Frames does now.
- **Timeline**: thumbnails at 2px gutters; a year header (title-lg) when the year changes, day headers in title. The scrubber on the right edge is 4px wide in outline-variant, grows to 8px on hover, with year labels in caption on-surface-variant and a primary handle; the hover tooltip shows "March 2025" in a float-1 pill. The memories row ("On this day") sits above the first day as 160×220 cards at 16px radius, with a title over a bottom gradient (black 60% → 0), white text.
- **Viewer**: black, full-bleed. The top and bottom control bars use a gradient scrim (black 55% → 0, 120px tall) with white 24px icons in 40px circular hit areas, which get a white 12% fill on hover. Prev/next arrows appear on hover or keyboard focus only. The details panel opens on the right, 360px, in dark surface tokens regardless of theme, with sections (date, location mini-map, camera, people, tags, path in monospace) separated by 24px, not by lines. Slideshow and memory playback hide all chrome after 2s of no input.
- **People**: a grid of 128px circles with 24px gaps; hidden people behind a "Show hidden" text button. The person page has a 160px circle, headline name (editable inline with a pencil on hover), count in body-sm, then the timeline. Merge and face-suggestion flows use the standard dialog.
- **Albums / Places / Tags / Folders**: cover grids (`grid-auto-fill-48`), sort and view controls as a segmented control (full radius, outline border, selected primary-container) on the page header row, right-aligned. The folder tree in the sidebar uses 36px rows with chevrons in on-surface-variant.
- **Explore**: stacked sections (People, Places, Things), each a title-lg header with a "View all" text button, then one horizontal row of faces or covers that clips at the panel edge (no carousel arrows; keyboard focus scrolls them into view).
- **Map**: full-bleed below the top bar. Use the existing light or dark map style matching the theme. Clusters are primary circles with on-primary counts and a 2px surface ring; single photos are 40px rounded-lg thumbnails with a 2px white ring and float-1. The selection drawer slides in from the end as a 360px surface panel. The offline tile endpoint is unchanged.
- **Search and filters**: results are the timeline grid. The filter panel is a 320px surface side panel with title-sm section labels, chips for quick filters, and the temporal picker at its tight radii.
- **Settings (user and admin)**: one column, max width 720px, centred in the panel. Each group is a surface-container card (12px radius, no border) holding rows of title-sm label, body-sm description, control on the right, with outline-variant dividers inset 16px. Switches use primary. Page title in headline. The admin settings search field matches the top-bar field at 40px.
- **Utilities** (duplicates, large files, cleanup, face cleanup): same page frame as settings, but full width for the grids. The duplicates compare view puts candidates side by side on surface-container, with "Keep" as a tonal button and "Move to bin" in error.
- **Dialogs and menus**: dialogs at 24px radius, surface, float-2, max width 560px, title-lg title, actions right-aligned (text button, then filled button). Menus at 12px radius with float-1, 40px items with 20px icons.
- **Focus**: every interactive element shows `outline: 2px solid var(--immich-ui-primary-600); outline-offset: 2px` on `:focus-visible`. On thumbnails the ring is inset (`outline-offset: -3px`) with a 1px white inner ring (box-shadow) so it shows on any photo.

### Android

- **Shell** (`home.dart`): keep the three destinations (Photos, Collections, Search) and the fade-through between tabs (move it to the `base` token). The NavigationBar sits on chrome with a primary-container indicator; icons outlined and filled per the table.
- **Photos** (`timeline.dart`): a `SliverAppBar` (floating, snap) on surface with the logo + "Frames" wordmark, `IndexChip` and Settings. Memories row: 128×176 cards at 16dp radius, title over a gradient. Grid at 2dp gutters with 4 columns by default (pinch 3–7 kept). Day headers in titleMedium, year headers in titleLarge. The scrubber thumb is a 40×48 primary-container pill holding a year label in labelMedium.
- **Viewer** (`viewer.dart`): black, edge-to-edge, system bars hidden while chrome is hidden. Top and bottom bars over the same gradient scrim as web. Info (`info.dart`) opens as a `DraggableScrollableSheet` in dark surface tokens with sections like web's details panel.
- **Collections** (`collections.dart`, `albums.dart`, `people.dart`): headline "Collections" app bar; a row of 4 shortcut tiles (Favourites, Places, Tags, Folders) as surface-container cards at 12dp radius with a 24dp icon and label; then People as a horizontal row of 72dp circles; then Albums as a 2-column cover grid.
- **Search** (`search.dart`, `search_jump.dart`): a full-radius search field at the top (filled surface-container, 56dp), suggestion chips under it, results in the timeline grid. Empty state per the shared pattern.
- **Map** (`map.dart`): `flutter_map` with the same tile route. Markers and clusters as on web.
- **Settings** (`settings*.dart`): grouped cards (surface-container, 12dp radius) of `ListTile`s, headline title, group labels in titleSmall on-surface-variant. Stats (`settings_stats.dart`) use primary bars on surface-container-high tracks.
- **Cleanup and edit** (`cleanup*.dart`, `edit.dart`): standard app bar, filled primary for the main action, error colour for removal. The rewind calendar cells use a primary-container to primary ramp for density instead of ad-hoc colours.
- **Connect** (`connect.dart`): chrome background, logo centred, headline "Connect to your PC", body steps, then the QR scanner in a 24dp-radius frame and the code field below. This is the first screen, so it carries the most brand: the logo gradient is the only gradient in the app.
- **Bottom sheets and dialogs**: as in the component themes. Every sheet has a drag handle and a titleLarge title.

## Accessibility requirements

- Text contrast 4.5:1 and non-text UI (borders of inputs, focus rings, icons that carry meaning) 3:1, in both themes; the tables above are the source of truth. Add any new pair to `gallery-theme.spec.ts` (web). `contrast.ts` already has the helper.
- Visible focus on every interactive element (web `:focus-visible` as specified). Keyboard paths that exist today keep working: shortcuts, arrow navigation in the viewer, Escape closes overlays, the focus trap in the overlay sidebar, and focus returning to the trigger.
- Targets: at least 40×40px on web and 48×48dp on Android, including thumbnail check circles (the hit area is larger than the glyph).
- State is never colour alone: selection has a check, active nav has a filled icon and a pill, errors have text.
- Every icon-only button has an accessible name (web `aria-label` or `title`, Android `tooltip`, which also gives semantics).
- Text scaling: Android layouts must not clip at 200% font scale (rows grow, no fixed-height text containers except thumbnails). Web works at 200% browser zoom without horizontal scroll at 1280px.
- Reduced motion on both platforms as in Motion.
- Text over photos always sits on a scrim that gives at least 4.5:1 against a white photo.
- Light and dark follow the system by default. The existing manual theme setting stays (web ThemeButton, Android `Settings.theme`).

## Implementation order

Each step builds and passes on its own:

1. Tokens: web `gallery-theme.css` (+ spec updates), Android `main.dart` ThemeData + `motion.dart`. Most of the look changes here.
2. Shell: top bar, sidebar, content panel (web); NavigationBar and app bars (Android).
3. Timeline, thumbnails, selection, scrubber, memories row.
4. Viewer and details panel.
5. People, albums, explore, map, search.
6. Settings, utilities, dialogs, empty states.

Verification per step: web `pnpm` build through the existing `frames.cmd` path offline, `svelte-check`, and the theme specs; Android `flutter analyze` where a Flutter SDK exists. Screenshots in light and dark at 1440 and 390px wide (web) and at a 412dp phone (Android).

## Out of scope

- New features, routes, settings or copy beyond empty-state sentences.
- New fonts, icon sets or illustration assets.
- PRODUCT.md (it still describes the retired Vue UI) is a separate update.

## Google Photos direction (2026-12-08, supersedes the colour and shell sections above)

The user found "Mat board" too close to the old look and asked for a redesign that looks and feels like Google Photos (Material 3). Keep the Frames name, logo and Parkinsans; never use Google logos, names or assets. Where this section and the older ones disagree, this one wins: colour tokens, the chrome/panel shell, radii, elevation, nav, top bar and timeline details. Typography roles, spacing, motion tokens, icon table, a11y rules and constraints above still apply.

### Colour tokens (web `src/styles/gallery-theme.css`; Android should use the same hex)

| Role                                        | Light                             | Dark                              | Web variable                                                       |
| ------------------------------------------- | --------------------------------- | --------------------------------- | ------------------------------------------------------------------ |
| page / surface (also chrome)                | `#FFFFFF`                         | `#131314`                         | `--immich-ui-light`, `--gallery-chrome`                            |
| raised (menus, dialogs, select bar)         | `#FFFFFF` + shadow                | `#1E1F20`                         | `--gallery-surface-raised`                                         |
| surface-container (search, inputs)          | `#E9EEF6`                         | `#282A2C`                         | `--immich-ui-gray` (`bg-subtle`)                                   |
| surface-container-high (hover)              | `#DDE3EA`                         | `#333537`                         | `--gallery-surface-container-high`                                 |
| hover fill                                  | `#1F1F1F` at 8%                   | `#E3E3E3` at 8%                   | `--gallery-hover`                                                  |
| on-surface (text)                           | `#1F1F1F`                         | `#E3E3E3`                         | `--immich-ui-dark`                                                 |
| on-surface-variant (secondary, icons)       | `#444746`                         | `#C4C7C5`                         | `--immich-ui-muted`                                                |
| outline / outline-variant                   | `#747775` / `#C4C7C5`             | `#8E918F` / `#444746`             | `--gallery-outline` / `--immich-ui-default-border`                 |
| primary                                     | `#0B57D0`                         | `#A8C7FA`                         | `--immich-ui-primary-500` (and 600)                                |
| primary-container (nav pill, selected tile) | `#D3E3FD`                         | `#004A77`                         | `--immich-ui-primary-100`                                          |
| on-primary-container                        | `#041E49`                         | `#C2E7FF`                         | `--immich-ui-primary-950`                                          |
| error / success / warning                   | `#B3261E` / `#146C2E` / `#8A5300` | `#F2B8B5` / `#6DD58C` / `#F5C16C` | `--immich-ui-danger-500`, `--gallery-success`, `--gallery-warning` |

- Gray ramp is Material neutral: 50 `#F8FAFD`, 100 `#F0F4F9`, 200 `#E9EEF6`, 300 `#DDE3EA`, 400 `#C4C7C5`, 500 `#8E918F`, 600 `#5E5E5E`, 700 `#444746`, 800 `#282A2C`, 900 `#1E1F20`, 950 `#131314` (light override: 400 `#747775`, 500 `#444746` for text).
- Radii: sm 8, md 12, lg/xl 16, 2xl/3xl 28 (dialogs 28). Timeline thumbnails stay square at rest.
- Elevation: Material shadows (`--gallery-float-1` = `0 1px 2px rgb(0 0 0/.3), 0 1px 3px 1px rgb(0 0 0/.15)`, `--gallery-float-2` = `0 4px 8px 3px rgb(0 0 0/.15), 0 1px 3px rgb(0 0 0/.3)`). Dark raised things use `#1E1F20`.
- Type: Parkinsans on the M3 scale (headline 32/40, 28/36, title-large 22/28, title-medium 16/24, body 14-16, label 14/500). Page titles 24-28 regular, day headers 16/500.

### Shell (web)

- One surface: page, top bar and nav are all the page colour. No grey chrome band, no rounded content card, no gutters (admin pages too).
- Top bar 64px, no border; a soft shadow appears only once the timeline or page scrolls under it (CSS scroll-driven animation, `--frames-page-scroll`). Left: hamburger (narrow/rail), Frames logo + wordmark in the 256px nav column. Then a left-aligned search field, max 720px, 48px, fully rounded, `bg-subtle`, magnifier, placeholder "Search your photos"; focused it turns raised (white/`#1E1F20`) with float-1. Beside it: the compact sort icon and the filter (tune) button. Right: compact status chip (icon + short label; detail only at 2xl), settings, admin (hidden under 768px). No avatar, bell or theme toggle.
- Left nav 256px, no background of its own; 48px fully rounded pills inset 12px, 24px outlined icons; active = primary-container fill, on-primary-container label at weight 600, filled icon; hover = 8% on-surface. Rail (80px) under 1280px, overlay under 850px.
- Filters: the side panel is closed by default (localStorage key `frames-filter-collapsed`, renamed so old saved "open" values no longer apply) and opens from the tune button next to the search field (`pageFilterManager`). The Years/Months/All control lives at the top of that panel, not on the timeline; on phones the floating one only shows while a non-day grouping is active.

### Timeline (web)

- Justified rows, 4px gaps, target row height 220px desktop / 100px phone. Day headers "Mon, 30 Nov" (year when not current), 16px/500, 56px tall; the check circle appears on hover and stays while selecting.
- Thumbnails: no hover lift or zoom. Hover = top gradient (black 35%) + white outlined check top-left. Selected = image insets (scale 0.88) into a 16px-radius frame on a primary-container tile, filled primary check on a white disc.
- Selection bar replaces the top bar: raised surface + float-1, close, "3 selected" at 22px regular, action icons right.
- Scrubber: track, year labels and dots appear only on hover/focus; the position line stays; the hover/drag tooltip is a raised pill ("Nov 2026").

### Viewer, menus, dialogs (web)

- Viewer stays pure black. Top bar: back left; share, edit, info, favourite, delete, more right (zoom, copy and rotate moved into More). Top bar and prev/next fade out after 3s without pointer/key input (cursor hides too); hovering them keeps them.
- Info panel 360px, follows the theme (white in light); title 22px regular. The editor panel stays dark.
- Slideshow controls: a raised `#1E1F20` pill with blur, outlined icons.
- Filter panel: no border or header rule; year/month cells are tonal chips on surface-container, selected = primary-container; inputs filled without outline.
- `ControlAppBar` (search, selection, album bars): full-width 64px rectangle on the page colour, no floating pill.
- Menus: raised surface (white / `#1E1F20`), 8px radius, 48px rows, 20px muted icons, regular weight, 8% hover.
- Dialogs: 24px regular title, no header/footer rules, right-aligned primary text buttons (error colour for destructive).

### Android

Match the same tokens: `ColorScheme` from the table above (surface = page, `surfaceContainer*` from the neutral ramp, primary `#0B57D0`/`#A8C7FA`, secondaryContainer = primary-container), app bars and NavigationBar on the page colour with elevation 0 (shadow only when scrolled under), NavigationBar indicator primary-container, search field 48-56dp fully rounded on surface-container, 4dp grid gaps, selected tiles as above, dialogs 28dp radius.

### Collections, settings, admin (web)

- Page titles (UserPageLayout) 26px regular; admin breadcrumb titles 22px; Explore section titles 22px regular, names 14px/500, place covers 16px radius, no hover zoom.
- Settings accordions and the Utilities list are plain rows on the page with outline-variant dividers, 16px regular title, 14px muted subtitle, 8% hover; Utilities section labels 14px/500 primary.
- Admin job cards are outlined (12px radius) on the page colour; Active stat = primary-container, Waiting = surface-container; side actions are primary text buttons behind a divider. Face cleanup chooser cards are outlined, no glow, lift or shadow.
- Tags/Folders: breadcrumb row is a flat ghost bar with muted links; folder tiles are outlined. Sidebar storage has no card. Map: 16px radius, raised control groups.
- Albums: no All/Owned/Shared filter (one library), compact sort/group labels, view toggle hidden under 768px. Add-all button is a primary text button. Person header: no avatar shadow, regular name.
- Empty states: 240px muted illustration, 22px regular title, 14px muted text; Memories gets one. Copy never mentions upload, accounts or sharing (overrides in standalone/gallery-overlay.mjs EN map and gallery/i18n en.json files).
