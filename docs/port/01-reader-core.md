# 01 — Reader core and app shell (Android → iOS SwiftUI porting spec)

Source of truth: Android app "نتلو" v0.23.0 (versionCode 68), Kotlin + Jetpack Compose, at
`/Users/zahmee/Documents/quran_android/mushaf_app/app/src/main/java/com/mushaf/reader` (read-only).
Paths below are relative to that package unless stated. This document covers the mushaf reader,
its header, full-screen mode, progress bars, hizb/juz labels, the ayah card, display settings,
the settings screen, themes, typography, the index, the feature guide, About and Sources.

Out of scope here (separate specs): search, notes, statistics/khatma map, recitation, tafsir /
explanation sheet, share image/audio/video, backup/cloud sync, tafsir library downloads, Ana'a.
Where the reader core hands off to them, the hand-off point is described.

Conventions:
- "dp"/"sp" → iOS points (1 dp ≈ 1 pt). Colors are sRGB hex `#RRGGBB` (alpha given separately).
- The whole reader UI runs in **RTL** (`LayoutDirection.Rtl` forced in `ReaderScreen`). In iOS set
  `.environment(\.layoutDirection, .rightToLeft)` at the root and `Locale(identifier: "ar")`.
  "start" = right, "end" = left. Places where Android deliberately forces LTR are called out.
- All numbers shown to the user use Arabic-Indic digits (see §20).

---

## 1. App shell (MainActivity.kt)

- Single activity; every "screen" is a full-screen overlay drawn above the reader (no nav stack).
  iOS: one root `ReaderScreen` view in a `ZStack`, with overlays driven by a `ReaderScreenState`
  observable (see §2). Do not use `NavigationStack` pushes for these; use `fullScreenCover`-like
  overlays or a ZStack so the reader stays alive underneath.
- Edge-to-edge, **system bars hidden** (immersive, bars reappear transiently by swipe). iOS:
  `.statusBarHidden(true)`, `.persistentSystemOverlays(.hidden)` (home indicator auto-hide),
  `.ignoresSafeArea()` on the page area; header still respects the top safe-area band (§6).
- Theme: `MushafTheme(paletteId = display.themeId)`. The window background is painted with the
  palette's exact `paper` color so there is no flash between launch screen and first frame.
  Launch background (`res/values/colors.xml`): light `#FBF7EF`, dark (`values-night`) `#141312`.
  iOS: Launch Screen background color asset with Any `#FBF7EF` / Dark `#141312`; root view
  `.background(palette.paper)`. Android also sets app night mode from `palette.dark`; iOS:
  `.preferredColorScheme(palette.dark ? .dark : .light)` on the root.
- Keep screen on: when `display.keepScreenOn` (default **true**) → Android `FLAG_KEEP_SCREEN_ON`.
  iOS: `UIApplication.shared.isIdleTimerDisabled = keepScreenOn` (re-apply on foreground; set
  false on background).
- Lifecycle: onStart → update check (Android-only Play in-app updates) + recitation foreground;
  onStop → `vm.commitSession()` (records reading session) + recitation background. iOS: observe
  `scenePhase` (.active / .background).
- App name string: `نتلو`.
- Orientation: all orientations; config changes handled in-place (no recreate). iOS: support all
  orientations on iPhone and iPad; the layout reacts to size class/size (§4.6, §6.1).

---

## 2. Screens, overlays and navigation paths

State holder (`ReaderScreenState.kt`) — booleans/optionals, all transient (not persisted):

| field | opens |
|---|---|
| `showGoTo` | Go-to-page dialog (§6.9) |
| `showIndex` + `indexTab` (0 surahs, 1 juz) | Index screen (§16) |
| `showSearch` (+ `search` session kept while closed) | Search screen (other spec) |
| `showSettings` | Settings screen (§13) |
| `showBackup` | Backup screen (other spec) |
| `showAbout` | About screen (§18) |
| `showStatsScreen`, `showKhatmaMap` | Stats / khatma map (other spec) |
| `showNotes`, `noteTarget` | Notes list / note editor dialog (other spec) |
| `showBookmarkManager` | Bookmark manage dialog ("إدارة العلامات") |
| `showTafsirLibrary` | Tafsir library dialog |
| `showReciterPicker`, `repeatFrom` | Recitation sheets (other spec) |
| `share` | Share sheet / ayah range picker (§11) |
| `fawaedPage` | Page fawaed sheet |
| `surahCardFor` | Surah info card sheet (from Index row ⓘ) |
| `headerVisible` (default true) | header vs. full-screen mode (§7) |
| `barOverflow: Set<String>` | which bar-placed actions didn't fit (shown in settings) |

Draw order (later = on top): page column → show-header button → page-side indicator → bottom
juz bar → recitation drawer → bottom banners column (search-return chip, cloud problem banner,
sync banner, update banner) → `ReaderOverlays` in this order: GoTo dialog, repeat sheet, share
(picker or sheet), reciter picker, stats, bookmark manager, khatma map, index, fawaed sheet,
surah card, settings, mobile-data dialog, backup, tafsir library, what's-new dialog, about,
search, notes, note editor.

Navigation paths (entry → target):
- Header surah chip → Index (tab السور). Header juz chip → Index (tab الأجزاء). Header page badge
  → Go-to-page dialog. Header ⚙ → Settings. Header "index" action → Index tab 0.
- Header/More actions: search, listen, fawaed, share page, bookmarks (jump menu), notes, stats,
  index, theme (palette menu), fill toggle, hide header. More menu always ends with
  «دليل الميزات» (opens web guide) and «حول التطبيق» (About).
- Index → row tap: close index, jump to page. Index ⓘ (top bar) → About (stacks above Index).
  Index row ⓘ (surahs) → Surah card sheet → «open surah» closes card + index, jumps.
- Settings → «النسخ الاحتياطي» → Backup (above settings). Settings → «حول التطبيق» → About.
  Settings → «مكتبة التفاسير» → Tafsir library dialog.
- About → «النسخ الاحتياطي والاسترجاع» → closes About, opens Backup. About → Sources (dialog).
- Long-press on ayah → Ayah card (§10) → explanation sheet / recitation / bookmark / note / copy /
  share.

Back behaviour (Android BackHandler; iOS: each overlay's close/back button, plus swipe-down for
sheets; optionally an edge-swipe gesture):
- Each open screen closes itself (stats, khatma map → back to stats, index, search, notes,
  settings, backup → back to settings, about → back to whatever opened it).
- When no screen is open and the header is hidden, Back restores the header (instead of leaving).

"Reader visible" (`canRead`) = no screen/dialog/sheet open, no selected ayah, no busy backup,
window focused. It drives the reading-session clock (`vm.setReaderVisible`) and the
reading-position labels.

---

## 3. Assets and data model

### 3.1 Page images — `assets/pages/{1..604}.webp`
- 604 files, each **1106 × 1789 px**, WebP, ~60 MB total, white paper / black ink scan of the
  Madinah mushaf (King Fahd Complex). Page count = number of files in the folder.
- Only one (light) set ships; every theme recolors at draw time (§14.2).
- iOS: put in an asset folder reference (not an asset catalog), load with
  `UIImage(contentsOfFile:)` (WebP decodes natively on iOS 14+). Decode off-main and cache the
  current ±1 pages (Android preloads 1 page each side). Consider downsampling to screen size with
  `CGImageSourceCreateThumbnailAtIndex` for memory.

### 3.2 `assets/surah_headers/{1,2}.webp`
- 1089 × 124 px; ready-made framed headers for al-Fatiha and al-Baqarah. Used **only by share
  image export** (`share/SurahHeaders.kt`), not by the reader page. Other surahs' headers are
  cropped from their opening page (`SurahHeaders.BOXES`: page, top, bottom, left, right).

### 3.3 `assets/data/ayah_regions.json` (4.8 MB)
Top level:
```json
{
  "coordinate_space": {"image_width": 1106, "image_height": 1789},
  "params": {"left_margin": 8.0, "right_margin": 1098.0, "marker_half_width": 30.0,
             "decorated_pages_measured_per_line": [1, 2], "line_h": 118.0, "band_h": 101.5,
             "verified_endpoint_count": 6236, "...": "generator diagnostics, ignore"},
  "records": [ /* 6236 records, sorted by page then mushaf order */ ]
}
```
Record (real example, page 2):
```json
{"page": 2, "verse_key": "2:4", "surah_number": 2, "surah_name_ar": "البقرة",
 "surah_name_en": "Al-Baqarah", "ayah_number": 4,
 "text_uthmani": "وَٱلَّذِينَ يُؤْمِنُونَ بِمَآ أُنزِلَ إِلَيْكَ وَمَآ أُنزِلَ مِن قَبْلِكَ وَبِٱلْـَٔاخِرَةِ هُمْ يُوقِنُونَ",
 "text_imlaei": "وَالَّذِينَ يُؤْمِنُونَ بِمَا أُنزِلَ إِلَيْكَ وَمَا أُنزِلَ مِن قَبْلِكَ وَبِالْآخِرَةِ هُمْ يُوقِنُونَ",
 "juz": 1, "hizb": 1, "rub": 1, "is_sajdah": false, "sajdah_number": null,
 "center_x": 213.5, "center_y": 1202.5,
 "rects": [{"x": 174, "y": 1054, "w": 355, "h": 102},
           {"x": 184, "y": 1152, "w": 730, "h": 102}]}
```
Schema / semantics:
- Coordinates are **image pixels**, origin top-left of the 1106×1789 page image, y down. Never
  mirror them in RTL.
- `rects`: one highlight band per line the ayah occupies, ordered **top to bottom** (verified),
  1–15 rects, never empty. Band height ≈ 102 px on a 118 px line pitch (a ~16 px strip between
  lines belongs to no ayah). Text runs right→left, so the ayah **starts** at the right end
  (`x+w`) of `rects.first` and **ends** at the left end (`x`) of `rects.last`.
- `center_x/center_y`: centre of the printed end-of-ayah marker (۝ with number).
- `juz` 1..30, `hizb` 1..60, `rub` 1..240 (global quarter number; quarter-in-hizb =
  `(rub-1)%4+1`). `sajdah_number` may be null → treat as 0. `text_uthmani` may have a leading
  space (e.g. `" الٓمٓ"`); Android shows it as-is (centered), trimming is harmless.
- `text_imlaei` is used only by search.
- Defaults if missing: image 1106×1789.

Kotlin model (`data/AyahMarker.kt`): `AyahRect(x,y,w,h: Float)` with `contains(px,py)` inclusive
on all edges; `AyahMarker(page, verseKey, surahNumber, surahNameAr, surahNameEn, ayahNumber,
textUthmani, textImlaei, juz, hizb, rub, isSajdah, sajdahNumber, centerX, centerY, rects)`.
Derived maps: `byPage: [Int: [AyahMarker]]` (JSON order), `keyToPage: [String: Int]`.
Load once, off the main thread (Android `Dispatchers.IO`); UI shows empty pages / "جارٍ التحميل…"
until loaded. iOS: `Codable` structs + `JSONDecoder` in a `Task.detached`.

### 3.4 `assets/data/hizb_markers.json` (59 KB) — printed hizb stars
```json
{"coordinate_space": {"image_width": 1106, "image_height": 1789},
 "source_sha256": "c0943c…", "reference": {"page": 17, "x": 1058, "y": 76, "w": 24, "h": 24},
 "division_starts_without_star": ["1:1","4:1","5:1", "... 41 keys ..."],
 "records": [
   {"page": 5, "verse_key": "2:26", "juz": 1, "hizb": 1, "rub": 2,
    "x": 107, "y": 423, "w": 24, "h": 24, "match_score": 0.8025, "image_sha256": "ad9a…"}
 ]}
```
- 199 records. Loader (`data/HizbMarker.kt`) validates strictly and on any failure the whole file
  is dropped (`getOrDefault(emptyMap())`): coordinate space must equal the ayah one; each
  `verse_key` must be the first ayah of its rub (first ayah in mushaf order per distinct `rub`),
  unique; `page/juz/hizb/rub` must match that ayah; bounds positive and inside the image.
- Model: `HizbMarker(page, verseKey, division: Division(juz, hizb, quarter), bounds: AyahRect)`.
  Grouped by page. Ignore `match_score`, `image_sha256`, `reference`, `division_starts_without_star`.

### 3.5 Juz layout — `data/JuzLayout.kt` (deliberately EVEN, do not "fix")
- Juz 1 = pages 1–21 (21 pages), juz 2..29 = 20 pages each (juz n starts at `22 + (n-2)*20`),
  juz 30 = pages 582–604 (23 pages). Constants: FIRST_JUZ_PAGES=21, MIDDLE_JUZ_PAGES=20,
  LAST_JUZ_FIRST_PAGE=582, LAST_JUZ_PAGES=23, JUZ_COUNT=30, DEFAULT_PAGE_COUNT=604.
- `positionOf(page) -> (juz, pageInJuz 1-based, pagesInJuz)`; page clamped to 1..pageCount.
  ```
  p<=21: (1, p, 21); p>=582: (30, p-581, 23);
  else juz = 2 + (p-22)/20; start = 22 + (juz-2)*20; (juz, p-start+1, 20)
  ```
- Used by the header juz chip/ring/percent and the bottom juz bar. NOTE: the **Index juz list**
  uses the real juz starts from `ayah_regions.json` (juz 7 starts p.121, juz 11 p.201), so the two
  disagree on pages 121 and 201 on purpose.
- `sections(totalPages)`: consecutive ranges per juz (khatma map).

### 3.6 Printed divisions — `data/QuranPagePosition.kt`
`fromAyahs(pageAyahs)`: sort by (surah, ayah); if any ayah has juz∉1..30, hizb∉1..60, rub∉1..240,
or `(hizb-1)/2+1 != juz`, or `(rub-1)/4+1 != hizb` → nil. Divisions = distinct
`Division(juz, hizb, quarter=(rub-1)%4+1)` in order; `start` = first, `boundary` = second (if a
new quarter starts inside the page).

### 3.7 Derived indexes (ReaderViewModel)
- `surahIndex()`: per surah, lowest page it appears on → `SurahEntry(number, nameAr, firstPage,
  ayahCount)`, sorted by number. `ayahCount` from a static 114-entry table (`SurahAyahCounts`) —
  equivalently the max `ayah_number` per surah in the JSON.
- `juzIndex()`: per `juz` field, lowest page and count of distinct verse keys →
  `JuzEntry(number, firstPage, ayahCount)`.
- `surahProgressPercent(page, surah)`: surah's page range [first..last page where any ayah of it
  appears]; `span = last-first+1`; `pos = clamp(page-first+1, 1, span)`; `pos*100/span`
  (integer division).
- Header surah = **first marker** of the current page (`markersForPage(page).first`), so on a page
  where a new surah begins mid-page the header still names the previous surah.
- `surahNameAr(n)`: from loaded data; falls back to the number as text.
- `neighbourAyah(ayah, ±1)`: previous/next in mushaf order (crosses surahs).
- `markerFor(surah:ayah)`.

---

## 4. Page rendering (MushafPage.kt)

### 4.1 Inputs
`MushafPage(model, recolor, palette, markers, imageWidth=1106, imageHeight=1789, selectedAyah,
bookmarkColors: [verseKey: Color], noteMarks, onLongPressAyah(marker, tapPoint, ayahScreenRect),
fillScreen, pageOverlay(baseScale, viewportTop(), viewportHeight))`. The page view clips to its
bounds. The pager area itself has horizontal padding = curved-edge margin (§12, `edge_margin`),
and its background is `colorScheme.background` (visible around a fitted page).

### 4.2 Three sizing modes
Let W,H = available size (pt or px, consistent), imgW=1106, imgH=1789,
`fitScale = min(W/imgW, H/imgH)`, `widthConstrained = W/imgW <= H/imgH` (fitting by width leaves
spare space top/bottom = tall/narrow screen).

1. **Whole page** (`fillScreen == false`): content size `imgW*fitScale × imgH*fitScale`, centered
   both ways. Offsets `offX = (W-cw)/2`, `offY = (H-ch)/2`. No scroll.
2. **Stretched** (`fillScreen && widthConstrained` — portrait phone, folded cover screen): content
   laid out at `fitScale` (cw × ch), centered horizontally (`offX=(W-cw)/2`, top at 0), then
   **scaled vertically only** by `stretch = max(1, H/ch)` with transform origin top-left. Full
   width visible, glyphs get slightly taller; no cropping, no scroll. Everything drawn inside
   (highlights, overlays, hizb labels) is stretched with it.
3. **Filled width + vertical scroll** (`fillScreen && !widthConstrained` — landscape, unfolded
   foldable, iPad): `scale = W/imgW`, content `W × imgH*scale`, in a vertical ScrollView starting
   at the top (fresh per page). This is the only scrolling mode. A "more below" fade (§4.5) is
   pinned to the bottom edge.

`fillScreen` is stored separately for narrow and wide windows: `wide = windowWidthDp >= 600`
(`ReadingStore.WIDE_SCREEN_DP`). Default **true** for both (wide falls back to the narrow value
until changed). Toggling only flips the value for the current kind of window.

iOS: compute in a `GeometryReader`; mode 2 = `Image.resizable().frame(width:cw,height:ch)
.scaleEffect(x:1,y:stretch,anchor:.topLeading)` inside a container with the overlays in the same
transformed layer; mode 3 = `ScrollView(.vertical)` with the content at `W × imgH*W/imgW`.

### 4.3 Layer stack inside the page content (bottom → top)
All shapes are drawn in content coordinates = image px × `baseScale` (fitScale or W/imgW).
1. **Image**, FillBounds into the content box, with the theme recolor (§14.2):
   light themes: draw image, then a rect of `paper` with **Multiply** blend (skipped for white).
   Dark themes: color-matrix filter on the image.
2. **Note marks** (inside the image's draw, blended): for each ayah on the page whose verseKey has a
   note (and `show_note_marks`): `line` = `h` of the rect containing (centerX, centerY), else last
   rect's `h`; `reach = line*0.42`; circle centre `((centerX+reach)*s, (centerY-reach)*s)`, radius
   `line*0.12*s`, color `NoteColor #8D6E63` at alpha `note_mark_opacity/100` (default 0.45),
   blend **Multiply** on light pages, **Screen** on dark pages (dark = palette uses filter).
   iOS: `Canvas` with `context.blendMode = .multiply/.screen` in the same layer as the image
   (use `.drawingGroup()` / `compositingGroup`).
3. **Bookmark bands**: for each visible bookmarked ayah (where two slots share an ayah the lower
   slot index wins), each rect filled with slot color @ alpha **0.22**, rounded corner radius
   **8 px (canvas pixels, not dp)**.
4. **Selected (long-pressed) ayah**: each rect filled `AyahSelectionColor #276F54` @ **0.20**,
   corner 8 px. Shown only if the selected marker is on this page.
5. `pageOverlay`:
   - **Recitation highlight** (ayah being recited): `StatusBlueColor #2F6FE4` @ **0.16**,
     corner 8 px.
   - **Search flash** (`SearchFlash.kt`): color `#F4511E` @ `0.32*level`, corner **8 dp**.
     Animation of `level`: 0→1 (260 ms) →0.3 (320 ms), twice; →1 (260 ms); hold 5000 ms; →0
     (900 ms); then clear. Any touch-down on the page clears it immediately. Re-triggering with a
     new token restarts. Used by search results, notes, sync, and after stepping in the
     explanation sheet.
   - **Hizb marker labels** (§9), only on the settled page.

Bookmark slot colors: gold `#D4A017`, violet `#7E57C2`, red `#C62828`, teal `#00A3B4`
(names الذهبية، البنفسجية، الحمراء، الفيروزية). Hidden slots (and all bookmarks when header
action "bookmark" is hidden) paint nothing.

### 4.4 Hit-testing (long press only) — `AyahHitTest.kt`
- **Only long-press** selects an ayah. A plain tap on the page does nothing (it does not toggle the
  header). Long press duration: platform default (~500 ms) → iOS `LongPressGesture(minimumDuration:
  0.5)` combined with a `DragGesture(minimumDistance:0)` to get the location, or a
  `UILongPressGestureRecognizer`.
- Convert the touch to image px:
  - whole page: `ix = (x-offX)/fitScale`, `iy = (y-offY)/fitScale`
  - stretched: `ix = (x-offX)/fitScale`, `iy = y/(fitScale*stretch)`
  - filled width: `ix = x/scale`, `iy = (y + scrollOffset)/scale`
- `pickAyah(markers, ix, iy)`:
  1. ayahs with any rect containing the point → the one whose marker centre is nearest
     (squared distance).
  2. else the ayah whose **nearest band** (point-to-rect distance², 0 inside) is smallest; ties →
     nearest marker centre. (Do not use nearest marker; it picks wrong ayahs in the gaps.)
- On hit: `vm.selectAyah(m)`, remember the ayah's on-screen bounds = union of its rects mapped by
  the same transform (`minX*sx+dx …`), open the ayah card (§10).
- Selection is cleared when the current page changes to a different page than the selected ayah's.

### 4.5 "More below" fade (filled-width mode only)
Bottom-pinned band, full width, height **64 pt**, no hit-testing. Visible while
`scrollOffset < maxScroll`; its alpha animates 0↔1 (default spring/tween ~300 ms). Vertical
gradient in the palette **ink** color: stop 0 alpha 0, stop 0.5 alpha `0.30*peak`, stop 1 alpha
`peak`, `peak = (dark ? 0.45 : 0.60) * animatedAlpha`. All stops from the same ink color (never
`Color.clear`).

### 4.6 Double-page / landscape / foldables
- There is **no two-page spread mode**. One page at a time on every screen.
- Landscape / wide (≥600 pt) behaviour comes from: fill mode 3 (width fill + scroll) or whole page
  (fitted, letterboxed left/right), single-row header (§6.1), and the separate wide `fillScreen`
  preference. Folding/unfolding re-evaluates `wide` live.
- iPad port: same rules (iPad is "wide"). A spread mode would be a new feature — not in Android.

---

## 5. Pager (ReaderPager.kt, ReaderScreen.kt)

- `HorizontalPager` (default) or `VerticalPager` when `vertical_paging` = true; 604 pages,
  index 0 = page 1, `beyondViewportPageCount = 1` (neighbours composed/preloaded).
- Horizontal under RTL: page 1 is the right-most; the **next page comes in from the left**, i.e.
  the reader swipes the finger **left→right** to advance (like a paper mushaf). iOS: either a
  `UIPageViewController` (transition `.scroll`, `semanticContentAttribute = .forceRightToLeft`)
  or `ScrollView(.horizontal)` + `LazyHStack` + `.scrollTargetBehavior(.paging)` +
  `.scrollPosition(id:)` with `.environment(\.layoutDirection, .rightToLeft)`; verify the
  direction on device.
- Vertical: page 1 at top, swipe **up** for the next page. In filled-width mode a vertically
  scrolling page inside a vertical pager: Android's nested scroll scrolls the page first, then
  pages. Reproduce with nested scroll (scroll the page to its end, then the pager moves).
- Initial page = stored `last_page` (default 1) clamped to 1..604.
- On current-page change (`pagerState.currentPage` = page nearest the viewport):
  1. clear selection if the selected ayah isn't on the new page;
  2. `vm.onPageVisible(page)` → reading session dwell tracking, mark visited, persist
     `last_page` immediately, record a page turn for reading sync if it differs from last;
  3. if a search-return chip is offered and `|page - returnPage| > 2`, drop the chip.
- Hizb labels and the reading-position overlay use the **settled** page and are hidden while
  scrolling.
- Jumps (index, go-to, bookmarks, search, notes) use `scrollToPage` (no animation). Recitation
  "follow page" uses `animateScrollToPage` unless the user is mid-swipe.
- `restorePageRequest` (after backup restore / sync "go"): scroll to it, then consume.

---

## 6. Header (ReaderHeader.kt, HeaderChips.kt, HeaderActions.kt, HeaderBarFit.kt)

Container: Surface `colorScheme.surface`, content `onSurface`, shadow elevation 1. Colors:
`quiet = onSurface @ 0.68`, `active = primary`. Button size `btnSize = big ? 40 : 32`, icon
`iconSize = big ? 24 : 20` (`big_buttons`, default true).

### 6.1 Layout selection
`singleRow = windowWidth > windowHeight || windowWidthDp >= 600`.

**Two-row (portrait phone):** column with horizontal padding = cutout horizontal inset + edge
margin.
- Row A ("camera-safe strip"), height `max(topInset - 6, btnSize)` where topInset = status-bar /
  cutout height (still reported while hidden). Start corner (right): ⚙ settings button (always,
  quiet tint, content description «إعدادات») + optional clock text. End corner (left): optional
  session timer text, then bar actions, then ⋮ More. The centre stays empty for the camera.
  iOS: use the top safe-area inset (Dynamic Island / notch) as `topInset`; place the two groups in
  the "ears" left and right of the island.
- Row B (info row), padding 8 h / 2 v: SurahChip aligned start (right), PageChip centred, JuzChip
  aligned end (left).

**Single-row (landscape / wide):** one row of height `btnSize`, vertical padding 2, horizontal
padding `8 + edgeMargin`, plus horizontal cutout insets, plus extra clearance when a camera hole
sits in the outer third of the top band (iOS: just honour leading/trailing safe-area insets).
- Start group (right): ⚙, optional clock, SurahChip (max width 160).
- Centre: PageChip.
- End group (left), spacing 4: JuzChip, optional timer, bar actions, ⋮ More.

### 6.2 Surah chip
Text, `labelMedium`, quiet color, 1 line ellipsis, rounded 6 clip, padding 4 h / 3 v; tap → Index
tab 0. Content: `[n ]` (if `show_surah_number`) + surah name + ` (count)` (if
`show_surah_ayah_count` and count>0) + ` P٪` (if `show_surah_progress`). Example
`٢ البقرة (٢٨٦) ٤٪`. Hidden when the page has no data yet.

### 6.3 Page chip / mushaf badge
Tappable (rounded 6, padding 6 h / 2 v) → Go-to-page dialog. Draws a tiny open mushaf (LTR
geometry): size `big ? 72×36 : 64×31`; stroke 1.35, corner radius 4.5, `pageTop = 1.5`,
`pageHeight = h - 3`.
- Active leaf (odd page → right half, even page → left half) filled `accent @ 0.13`.
- Outline round-rect `quiet @ 0.46` stroke.
- Spine line at centre `quiet @ 0.62` (inset 1 top/bottom), two faint lines at centre ±3
  `quiet @ 0.22`, width stroke/1.6 (from top+3 to bottom-4).
- Page number (Arabic digits) centred in the active leaf (leaf width = badge/2, padding 2),
  `big ? labelLarge : labelMedium`, ExtraBold, `onSurface`, no wrap.
Parity rule: **odd pages are right-hand pages, even pages left-hand**.

### 6.4 Juz chip
Row (rounded 6, padding 4 h / 3 v, spacing 5); tap → Index tab 1.
- Text `الجزء N` + ` P٪` if `show_juz_progress_percent`, where `P = pageInJuz*100/pagesInJuz`
  (integer). labelMedium, quiet.
- If `show_juz_progress_pages`: ring, size `big ? 24 : 21`, stroke 2.2; track full circle
  `quiet @ 0.20`; arc in accent from −90° (12 o'clock) with **negative** sweep
  `-(max(10°, fraction*360°))` (runs right→left over the top), round cap; number `pageInJuz`
  centred, labelSmall Bold accent. `fraction = pageInJuz/pagesInJuz` (§3.5 even layout).

### 6.5 Clock and session timer
Ticker every 1 s while either is shown.
- Clock (`show_clock`, default false): 12-hour `h:mm` + ` ص` (AM) / ` م` (PM), Arabic digits,
  hour 0→12. labelMedium SemiBold, padding 6 h, color from `clock_color` (default "muted" → quiet).
- Timer (`show_session_timer`, default true; shown only when a session has started,
  `sessionStartedAt > 0`): `m:ss` or `h:mm:ss`, Arabic digits, same style, color
  `session_timer_color` (default muted). Value = current reading-session duration (session clock
  runs only while "reader visible", §2).

Status color ids → colors (`headerStatusColor`): `red #E53935`, `green #2E9E45`,
`gold #C28A16`, `blue #2F6FE4`, anything else (`muted`) → the caller's muted color.

### 6.6 Header actions (single ordered list; order = bar order = menu order = settings order)

| id | title (label) | settings body | bar icon (Material) | action |
|---|---|---|---|---|
| search | البحث | بحث في نص المصحف وأسماء السور. | Search | open search |
| listen | الاستماع للتلاوة | تشغيل التلاوة من أول آية في الصفحة. | Headphones | play from first ayah of page |
| fawaed | فوائد الصفحة | ما يُستفاد من آيات الصفحة الحالية، من المختصر في التفسير. | Lightbulb | fawaed sheet for page |
| share | مشاركة الصفحة | إرسال الصفحة الحالية صورةً كما في المصحف. | Share | share sheet (page, no ayah) |
| bookmark | العلامات المرجعية | اختيار إحدى العلامات الأربع والانتقال إليها. | Bookmark (filled) / settings: BookmarkBorder | bookmark jump menu |
| notes | ملاحظاتي | ما كتبته على الآيات والسور، في مكان واحد. | StickyNote2 | notes screen |
| stats | إحصائيات القراءة | متابعة القراءة والختمة والجلسات. | BarChart / settings QueryStats | stats screen |
| index | الفهرس | فتح السور والأجزاء. | MenuBook | index tab 0 |
| theme | المظهر | اختيار مظهر المصحف من الأوضاع الستة. | Palette | palette menu |
| fill | عرض الصفحة كاملة | التبديل بين عرض الصفحة كاملة وملء الشاشة بها. | Fullscreen; when fill ON: FullscreenExit / settings WidthFull | toggle fillScreen(wide) |
| hide | توسيع مساحة القراءة | إخفاء رأس الصفحة للقراءة بلا مشتتات. | KeyboardArrowUp | headerVisible = false |

SF Symbols suggestion: magnifyingglass, headphones, lightbulb, square.and.arrow.up,
bookmark(.fill), note.text, chart.bar, book, paintpalette, arrow.up.left.and.arrow.down.right /
arrow.down.right.and.arrow.up.left, chevron.up, gearshape, ellipsis (vertical: ellipsis +
rotationEffect 90°), info.circle, questionmark.circle.

Notes: the "fill" label is always «عرض الصفحة كاملة» except the icon changes (the code also
returns the same string when fill is on). Default tint (color "muted"): bookmark = gold
`#D4A017` if any visible bookmark is set else quiet; fill = accent when fill is on else quiet;
others quiet. A chosen color (`button_colors[id]`) overrides via `headerStatusColor(choice,
defaultTint)`. Bookmark button is disabled (quiet @ 0.38) when no visible bookmark is set.

Visibility/placement per action: hidden (in `hidden_header_buttons`), on the bar (in
`bar_buttons`), or in More (visible and not in bar). Defaults: bar = {bookmark, fill, hide};
hidden = {"bookmark2"} (retired id, see §12).

### 6.7 Fitting bar actions (`HeaderBarFit.kt`)
```
requested = actions (in list order) where visible && inBar
slots = floor((room + 0.01) / slotWidth)
fit(requested, slots): if slots<=0 → []; if requested.count <= slots → all;
  else sort requested stably by priority [fill=0, hide=1, bookmark=2, others=3], take slots,
  return them in original display order.
```
- Two-row: `room = width - startCornerWidth - 6 - timerWidth(if shown) - btnSize(More)`,
  `slotWidth = btnSize` (no spacing). First-frame estimates: start = btnSize + (clock ? 64 : 0),
  timer = 72.
- Single-row: `endRoom = width/2 - pageChipWidth/2 - 8`; `room = endRoom - juzChipWidth - 4 -
  (timer ? timerWidth + 4 : 0) - btnSize`; `slotWidth = btnSize + 4`. Estimates: page chip
  `btnSize*2`, juz 112, timer 72. Measured widths only grow (avoid flapping while the timer
  ticks); reset when layout inputs change.
- Actions requested for the bar but not fitting go to More, and are reported as `barOverflow`
  (settings shows a red note under them, §13).

### 6.8 More menu (⋮, content description «المزيد»)
Dropdown items in order:
1. every visible action not drawn on the bar (icon tinted with its default tint using quiet for
   "active"; bookmark disabled when none set). "theme" opens the palette menu on the same anchor;
   "bookmark" opens the bookmark jump menu; others run the action.
2. (Android-only) Ana'a items, preceded by a divider.
3. divider (if anything above), «دليل الميزات» (HelpOutline) → open web guide hub (§17),
   «حول التطبيق» (Info) → About. These two are always present and cannot be moved.

Palette menu: the 6 palettes in order; each item shows a 16 pt circle filled with `paper`,
1 pt border `ink @ 0.55`, the Arabic label, and a check on the current one. Selecting applies
immediately and persists.

Bookmark jump menu: one row per visible slot: bookmark icon (filled if set, else outline) in the
slot color (disabled @ 0.38 if unset), title (`bookmarkTitle`: user name, or
`العلامة الذهبية`/…), second line `"{surah} {ayah} · ص {page}"` (e.g. `البقرة ٢٥٥ · ص ٤٢`) or
`غير مستخدمة`; unset slots disabled; tap → scroll to that page. Last row after a divider:
«إدارة العلامات» (Edit icon) → bookmark manager.

iOS: `Menu { … }` attached to the ⋮ button; nested palette/bookmark menus as submenus or a second
`Menu`/`confirmationDialog` — keep the same item order and texts.

### 6.9 Go-to-page dialog
Title «الذهاب إلى صفحة»; numeric text field, autofocused with keyboard; input filtered to digits,
max 4 chars; label `رقم الصفحة (١ – ٦٠٤)`; IME action Go; buttons «اذهب» (enabled iff 1..604) and
«إلغاء». Go → close and jump (no animation). iOS: `.alert` with `TextField` (`.keyboardType(
.numberPad)`) or a small sheet; accept Arabic-Indic digits too.

---

## 7. Full-screen mode (header hidden)

Entered via the "hide" action. The page area grows (header removed). Exit: tap the show-header
button, or Back.

iOS (owner's decision, 3 Dec 2026): a turned iPhone reads in full screen only. Turning it shows
the page in full screen whatever `headerVisible` is; there is no show-header button and More
leaves out «إظهار رأس الصفحة». `headerVisible` keeps the choice made upright, which comes back
when the phone is turned upright again. The iPad is unchanged.

### 7.1 Show-header button (`ShowHeaderButton`)
- Flush to the **physical left edge** (LTR positioning), slides vertically only.
- `floor = topInset + edgeMargin`; `maxY = max(floor, H - buttonHeight - edgeMargin)`;
  `travel = maxY - floor`; `y = floor + clamp(pos,0,1)*travel`. `button_pos_fraction` default
  −1 (never moved) → clamps to 0 (top). Drag: fraction += dy/travel live (memory only); persist on
  drag end/cancel.
- Visual: shape with left corners 0, right corners 11; fill `surface @ 0.92*a`; content alpha `a`;
  border 1 `onSurface @ 0.12*a`; shadow 4*a; `a = clamp(opacity/100, 0.25, 1)`
  (`show_header_button_opacity`, default 100). Min size 30×30; inner padding start 5, end 7,
  top 3, bottom 4; spacing 2; intrinsic-min width.
- Contents: grabber 11×2.5 pill `onSurface @ 0.5*a`; then (if `show_button_page`, default true)
  the page number labelMedium ExtraBold in `button_page_color` (default **red**, muted →
  `onSurfaceVariant`) @ a.
- Tap → `headerVisible = true`. Must not get a 48 pt min-touch inflation that pushes it off the
  edge (iOS: use `.contentShape` with the visual frame; it's fine to extend the hit area to the
  right only).

### 7.2 Page-side indicator (`PageSideIndicator`)
Only when header hidden and `show_page_side_indicator` (default **true**). Vertically centred bar
flush to the **right** edge for odd pages, **left** edge for even pages. Size
`thickness × length` (defaults 4 × 40), color `page_side_indicator_color` (default **green**),
alpha `opacity/100` (default 70). Only the two corners facing away from the edge are rounded,
radius thickness/2. No hit-testing.

---

## 8. Progress bars (ReadingProgressBars.kt)

Both fill **from the right**. Track = same color @ `0.18*opacity`, fill = color @ `opacity`.
Colors via `headerStatusColor(id, onSurfaceVariant)`.
- **Top surah bar** (`show_top_surah_bar`, default true): part of the column, directly between the
  header (or the top screen edge in full screen) and the pager — it takes height and does NOT pad
  for the camera/top inset. `fraction = surahProgressPercent(page, firstSurahOnPage)/100`.
  Defaults: color green, thickness 4, opacity 100.
- **Bottom juz bar** (`show_bottom_juz_bar`, default true): overlay at the bottom of the screen
  above the bottom safe-area inset (navigation bar padding) — it covers the page, doesn't resize
  it. `fraction = pageInJuz/pagesInJuz` (even layout). Defaults: color **red**, thickness 4,
  opacity 100.

---

## 9. Hizb / juz position labels

Both are gated by `show_reading_position` (default **false**) and by "allowed" =
`enabled && app resumed && readerVisible && no ayah card && no explanation sheet && !scrolling &&
no update banner visible`.

Visibility timing (`rememberReadingPositionVisible(key, allowed)`): whenever key or allowed
changes → hide; if allowed → show, wait **3000 ms**, hide. Fade in 160 ms, out 180 ms. No touch
interception.

### 9.1 Hizb star labels (`HizbMarkerLabels.kt`) — when the settled page has printed stars
For each star on the page (inside the page content layer so it follows fit/stretch/scroll):
- Starts its 3 s only once the star is fully inside the viewport (relevant in scroll mode).
- Label box: bg `lerp(paper, ink, 0.08) @ 0.97`, border 0.5 `ink @ 0.18`, radius 8, padding
  10 h / 4 v, max width `min(220, width - 8)`. Line 1: hizb label (labelMedium Medium, ink).
  Line 2: `الجزء N` (labelSmall, ink @ 0.8). Centered text.
- Position: centred horizontally on the star (`(x + w/2)*scale`), clamped 4 pt from edges; placed
  4 pt below the star; if it would overflow the content or viewport bottom, 4 pt above it
  (needed for the last-line star on page 371). Absolute (unmirrored) coordinates.

Hizb label strings (`hizbLabel()`): quarter 1 `الحزب N`, 2 `ربع الحزب N`, 3 `نصف الحزب N`,
4 `ثلاثة أرباع الحزب N` (N = hizb number 1..60).

### 9.2 Reading-position overlay (`ReadingPositionOverlay.kt`) — fallback when no star on the page
Bottom-centre of the pager area; bottom padding = (fill ? 0 : (H - fittedHeight)/2) + bottom safe
inset + 24; horizontal 16; max width 320. Box: bg `lerp(paper, ink, 0.08) @ 0.97`, border 0.5
`ink @ 0.18`, radius 12, padding 18 h / 9 v, spacing 2.
- Line 1 (bodyMedium Medium, ink): `الجزء {start.juz} · {hizbLabel(start)}` e.g.
  `الجزء ١ · ربع الحزب ١`.
- Line 2 if `boundary` (bodySmall, ink @ 0.8): if boundary.juz ≠ start.juz →
  `بداية الجزء {n} داخل الصفحة`, else `{hizbLabel(boundary)} يبدأ داخل الصفحة`.
Key = (page, position); restarts on each settled page.

---

## 10. Ayah action card (AyahActionCard.kt) — opened by long press

Container: full pager-area popup (focusable, dismiss on back / outside). The card is **as wide as
the page**: `pageWidth = fill ? boxW : min(boxW, boxH*1106/1789)`, centred horizontally.

Placement: `margin = 10`, `gap = 10`. The card shows up to **3** lines of ayah text, fewer (down to
1) until it fits wholly above or below the ayah's on-screen bounds. Top:
`above = ayah.top - h - gap` if `>= margin`; else `below = ayah.bottom + gap` if it fits above
`boxH - margin`; else margin (if more room above) or `boxH - h - margin`; clamped to
`[margin, boxH-h-margin]`. The upper part (above the action bar) is a vertical **drag handle**;
once dragged, the user position wins (clamped 0..boxH-h). Touch-down outside the card's vertical
band closes it (closing clears selection). The ayah stays highlighted (§4.3) while the card is
open.

Card visual: radius 20, `surface`, border 1 `primary @ 0.14`, shadow 12, bottom padding 10.
Top section (padding 18 h, centred):
- grabber 36×4 `onSurfaceVariant @ 0.3`, top 6.
- ayah `textUthmani` in `ReadingType.bodyLarge` (Noto Naskh 20/32), `onSurface`, centred,
  maxLines n, ellipsis, top 18 (omitted if text blank).
- reference row (top 6, or 16 without text): `{surah} • الآية {n}` titleMedium SemiBold primary,
  plus `۩ سجدة` badge if `is_sajdah` (labelSmall primary on `primary @ 0.15`, pill, padding 8/2).
- chips row (top 8, bottom 12, spacing 6): `صفحة N`, `الجزء N`, `الحزب N` — labelMedium
  `onSurfaceVariant` on `onSurface @ 0.06`, pill, padding 10/3.
- Close ✕ at top-end (top 2, end 4, 40 pt, icon 20) — content description «إغلاق».
Divider (horizontal padding 14, `outlineVariant @ 0.6`). Action bar: equal-width slots, padding
8 h / 8 top. Each action: 44 pt square, radius 14, background `tint @ 0.12` (neutral:
`onSurface @ 0.06`), icon 22 in tint (neutral: `onSurfaceVariant`); label below, labelMedium,
1 line, auto-shrinks down to 9 pt; optional ▾ (16) when the action opens a menu.

Actions in order:
1. **التفسير** (MenuBook, tint primary green) → close card, load explanation for the ayah, open
   the explanation sheet on the last-used source (other spec). Accessibility «التفسير والمعاني».
2. **استماع ▾** (PlayArrow, tint `#2F6FE4`) → menu: «من هذه الآية فما بعدها» (play from here),
   «الآية وحدها» (this ayah only), «التكرار والحفظ» (open repeat sheet from this ayah). Each
   closes the card and clears the selection.
3. **علامة** (only if header action "bookmark" is visible). Icon filled if a visible slot holds
   this ayah; tint = color of that slot, else of the single visible slot, else gold. If exactly one
   slot is visible → tap toggles it directly (no ▾). Else ▾ menu: one row per visible slot (as
   §6.8 but checked ✓ when it holds this ayah, always enabled) + «إدارة العلامات». Toggling:
   if the slot already holds this ayah → clear, else move the slot to this ayah. Toast:
   `أُزيلت {name}` / `حُفظت {name} على هذه الآية`, where name = title if it starts with
   `العلامة ` else `علامة «{title}»`. Slot 0 (gold) also feeds reading sync.
4. **ملاحظة ▾** (StickyNote2, filled if this ayah has a note; tint `#8D6E63`) → menu:
   «ملاحظة على هذه الآية» / «ملاحظتك على هذه الآية», and «ملاحظة على سورة {surah}» /
   «ملاحظتك على سورة {surah}». Opens note editor with title
   `ملاحظة على الآية {n} من سورة {surah}` (quote = ayah text) or `ملاحظة على سورة {surah}`
   (surah note uses ayah = 0).
5. **نسخ** (ContentCopy, neutral) → clipboard plain text `"{textUthmani}\n﴿{surah} • آية {n}﴾"`
   (just the reference if no text), label «آية قرآنية»; toast «تم نسخ الآية». Card stays open.
6. **مشاركة** (Share, neutral) → close card (selection kept until share sheet closes), open share
   session for this ayah's page with this ayah.

iOS: toasts → a small transient capsule overlay (2 s) since iOS has no Toast. Popup → overlay in
the ZStack with a full-size transparent tap catcher.

---

## 11. Ayah range picker (AyahRangePicker.kt) — used by "share" to choose a run of ayahs

Full screen: top bar title «اختر الآيات», subtitle `{surah} • الآية N` or
`{surah} • الآيات A–B`, action button «تم». Hint text: «اسحب أحد الطرفين، أو اضغط آية ليمتد
التحديد إليها — ولو في صفحة أخرى.» Horizontal pager of pages always in whole-page fit, page's own
long-press disabled. Overlay: run highlighted `primary @ 0.18`, corner 8 px; start handle at the
right end of the first line's rect (stem 2 pt, knob radius 9 above the line, x clamped inside the
page), end handle at the left end of the last line's rect (knob below). Drag a handle (grab radius
36) to move ayah by ayah with haptic "text handle move"; tap an ayah to extend to it. Run must
stay in one surah and within **3 pages** (`MAX_SPAN_PAGES`); exceeding → toast «يمتد التحديد إلى
ثلاث صفحات على الأكثر». Bottom bar: ◀ / «صفحة N» / ▶ (previous page is to the right). Details of
span rules belong to the share spec.

---

## 12. Display settings — keys, defaults, allowed values

Android persists in Preferences DataStore "reading". iOS: `UserDefaults` (or a `@Observable`
store backed by it) using the **same key names** so backups (other spec) can map 1:1. All
changes are written immediately. Settings are read once at startup before the first frame.

| key | type | default | allowed / notes |
|---|---|---|---|
| `last_page` | Int | 1 | 1..604 |
| `theme_id` | String | `light` | light, sepia, mint, dark, brown, navy (unknown → light). Legacy: if absent and `dark_theme`==true → `dark` |
| `fill_screen` | Bool | **true** | fill mode for narrow windows (<600 pt) |
| `fill_screen_wide` | Bool | = `fill_screen` | fill mode for wide windows (≥600 pt) |
| `vertical_paging` | Bool | false | |
| `keep_screen_on` | Bool | **true** | |
| `edge_margin` | String | `auto` | none=0, auto (measured), small=8, medium=14, large=22 pt |
| `show_note_marks` | Bool | true | |
| `note_mark_opacity` | Int % | 45 | 10..100 (slider step 5) |
| `hidden_header_buttons` | Set<String> | {`bookmark2`} | action ids |
| `bar_buttons` | Set<String> | {`bookmark`,`fill`,`hide`} | action ids |
| `button_colors` | Set<String> "id=color" | {} | color ∈ muted, green, red, gold, blue |
| `big_buttons` | Bool | **true** | |
| `show_clock` | Bool | false | |
| `clock_color` | String | muted | muted/green/red/gold/blue |
| `show_session_timer` | Bool | **true** | |
| `session_timer_color` | String | muted | |
| `show_surah_number` | Bool | false | |
| `show_surah_ayah_count` | Bool | false | |
| `show_surah_progress` | Bool | false | |
| `show_juz_progress_percent` | Bool | false | |
| `show_juz_progress_pages` | Bool | false | (the ring) |
| `show_reading_position` | Bool | false | hizb/juz labels |
| `show_button_page` | Bool | true | page number in show-header button |
| `button_page_color` | String | red | |
| `show_header_button_opacity` | Int % | 100 | 25..100 (choices 25/50/70/85/100) |
| `button_pos_fraction` | Float | −1 | −1 = never moved, else 0..1 |
| `show_bottom_juz_bar` | Bool | **true** | |
| `bottom_juz_bar_color` | String | **red** | |
| `bottom_juz_bar_thickness` | Int pt | 4 | 2, 4, 6, 9, 12 |
| `bottom_juz_bar_opacity` | Int % | 100 | 25, 50, 70, 85, 100 |
| `show_top_surah_bar` | Bool | **true** | |
| `top_surah_bar_color` | String | green | |
| `top_surah_bar_thickness` | Int pt | 4 | 2, 4, 6, 9, 12 |
| `top_surah_bar_opacity` | Int % | 100 | 25..100 choices |
| `show_page_side_indicator` | Bool | true | |
| `page_side_indicator_color` | String | green | |
| `page_side_indicator_thickness` | Int pt | 4 | 2, 4, 6, 9, 12 |
| `page_side_indicator_length` | Int pt | 40 | 24, 40, 64, 96, 140 |
| `page_side_indicator_opacity` | Int % | 70 | 25, 50, 70, 85, 100 |
| `bookmarks`, `bookmarks2`, `bookmarks3`, `bookmarks4` | Set<String> | {} | 0 or 1 verse key each (slots gold, violet, red, teal) |
| `bookmark_name_1..4` | String | absent | trimmed, whitespace collapsed, ≤20 chars; blank = color name |
| `hidden_bookmarks` | Set<String> | {} | slot indices "1","2","3" (slot 0/gold can never be hidden) |
| `visited_pages`, `read_pages` | Set<String> | {} | stats spec (read ⊆ visited) |
| `khatma_started_at` | Long ms | 0→now | stats spec |
| `defaults_version` | Int | — | migration stamp, current 1 |

Also device-local (not in backups) keys used by other specs: recitation_*, anaa_*, explanation_*,
pinned_sources, update_*, whats_new_seen (Int, last shown `WhatsNew.RELEASE`), cloud_*.

Legacy folding (apply on every read): `bookmark2` retired — if `bookmark2` is NOT hidden, remove
`bookmark` from hidden; remove `bookmark2` from hidden; if `bookmark2` was in bar, add `bookmark`
to bar; remove `bookmark2` from bar.

Defaults migration v1 (Android only, for installs from ≤0.6.9): writes old defaults
(fill_screen=false, big_buttons=false, show_session_timer=false, both bars off, juz bar blue,
edge_margin none, bar {fill, hide}, hidden {}) for existing installs. A fresh iOS app needs none
of this — just write `defaults_version = 1` and use the defaults above.

Edge margin `auto` (Android measures rounded-corner radius × 0.29 or waterfall inset, <4 → 0,
cap 22; unknown → 14). iOS: the safe area already handles notches; recommend `auto` = 0 on iPhone
portrait sides and use `safeAreaInsets` for landscape; or approximate `auto` with a device
display-corner radius × 0.29 capped at 22 (there is no public API for corner radius — treat
`auto` as `small` (8) on devices with rounded displays, i.e. all Face ID iPhones). Applies as
horizontal padding to the header (both layouts) and the pager, and as vertical inset for the
show-header button travel.

---

## 13. Settings screen (SettingsScreen.kt + components)

Full screen, bg `background`. Top bar `MushafTopBar(title «الإعدادات», subtitle = current tab
name)`. Below it icon-only segmented tabs (padding 12 h / 10 v) in this order, names used as
accessibility labels and subtitle:
`الواجهة` (palette), `القائمة` (menu), `المعلومات` (info), `التلاوة` (headphones),
`التطبيق` (phone). Each tab scrolls on its own: padding 16, spacing 16 between panels.

Building blocks:
- **SettingsPanel(title, body, icon)**: `MushafPanel` (radius 20, surface, 1 pt `outlineVariant`
  border, padding 16, no shadow) with `MushafSectionHeader` (36 pt icon badge radius 10 on
  `primaryContainer`, icon 18 primary; title titleMedium SemiBold; body bodySmall
  onSurfaceVariant), then 14 spacing, then rows.
- **ToggleSettingRow(icon, title, body)**: whole row tappable, padding 10 v, spacing 12; 32 pt badge
  (icon 16); title bodyLarge SemiBold, body bodySmall onSurfaceVariant; trailing Switch.
- **ActionRow**: like toggle without switch, title in primary.
- **Choice rows** (label left as bodySmall SemiBold onSurfaceVariant, a pill dropdown on the end:
  radius 12, fill `color @ 0.14` (color rows) or `primary @ 0.10`, border `@ 0.6`/`@ 0.45`,
  padding 10/6/8/8, ▾ icon):
  - ColorChoiceRow: هادئ (muted=onSurfaceVariant), أخضر, أحمر, ذهبي, أزرق — with 12/14 pt dots.
  - ThicknessChoiceRow: 2 رفيع جداً, 4 رفيع, 6 متوسط, 9 سميك, 12 عريض (sample line 24×t).
  - LengthChoiceRow: 24 قصير جداً, 40 قصير, 64 متوسط, 96 طويل, 140 ممتد (upright 4×length/4).
  - OpacityChoiceRow: 25 شفاف جداً, 50 شفاف, 70 متوسط, 85 خفيف, 100 معتم; menu items show
    `{label} ({n}٪)`; sample dot 16 at that alpha.
  - PlacementChoiceRow: label «المكان»; choices «الشريط العلوي» (Tune icon, accent) /
    «قائمة المزيد» (MoreVert, muted).
  - EdgeMarginChoiceRow: explanatory text (below), label «هامش الحواف المنحنية», choices:
    none «بدون» – «الوضع الحالي، بلا تغيير»; auto «تلقائي» – «يقيسه من انحناء جهازك»; small
    «صغير» – «هامش خفيف»; medium «متوسط» – «هامش معتدل»; large «كبير» – «لأشد الحواف انحناءً».
    Text: «تُبعد النقاط الثلاث وزر الإعدادات وأطراف الصفحة عن الزاوية المنحنية قليلاً، فلا
    يقتطعها انحناء الشاشة. القياس التلقائي يحتاج أندرويد ١٢ فأحدث، وإلا عومل معاملة «متوسط».»
    (iOS: rewrite the second sentence, e.g. drop the Android-version clause.)
  - Dividers between rows: `outlineVariant`, vertical padding 4.
iOS: use `Menu` with a custom label for the pills; `Toggle` for switches; keep custom panels
rather than a `Form` to match the look (or a `Form` with the same strings if simpler).

### Tab 0 — الواجهة
1. Panel «المظهر» / «لون ورق المصحف وحبره، ويتبعه لون واجهة التطبيق.» → **ThemeChoiceGrid**:
   rows of 3 tiles (spacing 10 h, 12 v). Tile: height 62, radius 10, fill `paper`, border 2 accent
   if selected else 1 `outlineVariant`; three ink bars (`ink @ 0.85`, height 4, radius 2, widths
   100%/100%/55%, spacing 7, padding 10 h / 14 v); label under it (labelMedium, SemiBold+accent if
   selected).
2. «تصفّح الصفحات» / «اتجاه تقليب صفحات المصحف.» → toggle «تصفّح رأسي» – «تقليب الصفحات بالسحب
   لأعلى وأسفل بدل اليمين واليسار.» (`vertical_paging`)
3. «أثناء القراءة» / «سلوك الشاشة ما دام المصحف مفتوحاً أمامك.» → toggle «إبقاء الشاشة مضاءة» –
   «منع إطفاء الشاشة وقفلها أثناء القراءة. إطفاؤه يوفّر البطارية.»
4. «علامة الملاحظات» / «نقطة صغيرة بجانب رقم كل آية كتبتَ عليها ملاحظة.» → toggle «إظهار علامة
   الملاحظات على الآيات» – «تُمزج العلامة بالصفحة فلا تحجب الحروف ولا التشكيل تحتها.»; when on:
   NoteMarkStrengthRow: label «قوة العلامة», value `N٪` (labelLarge primary), slider 10..100 step 5
   (saved on release), preview box (radius 12, surface bg, border) with text
   «إِنَّ ٱللَّهَ كَانَ عَلَيْكُمْ رَقِيبًا» (ReadingType.bodyLarge, centred) and a live note dot at
   (34% w, 42% h), radius 26% h, blend multiply (screen on dark).
5. «حواف الشاشة» / «للجوالات ذات الزوايا الدائرية أو الحواف المنحنية.» → EdgeMarginChoiceRow.
6. «رأس الصفحة الجديد» / «الإعدادات، عرض الصفحة، توسيع مساحة القراءة، ومعلومات الجلسة.» →
   HeaderLayoutPreview (row: [⚙ badge][«الساعة» pill if clock] … [«الجلسة» pill if timer][fill
   badge if visible][hide badge if visible][⋮ badge]; caption «الإعدادات ثابتة دائماً، أما البحث
   والفهرس وباقي الأدوات ففي قائمة المزيد.»); toggle «تكبير أزرار الرأس» – «يزيد مساحة الضغط على
   زر الإعدادات وعرض الصفحة والتوسيع وقائمة المزيد.»; toggle «عرض الساعة» – «إظهار الوقت الحالي
   بجانب زر الإعدادات.» + color «لون الساعة»; toggle «مدة الجلسة» – «إظهار مدة جلسة القراءة بجانب
   زر الإخفاء.» + color «لون مدة الجلسة».
7. «زر إظهار رأس الصفحة» / «الزر العائم في وضع كامل الشاشة، وإشارة اتجاه الصفحة.» → toggle «عرض
   رقم الصفحة في الزر» – «إظهار رقم الصفحة الحالية داخل زر إظهار الرأس.»; color «لون رقم
   الصفحة»; opacity «شفافية زر إظهار الرأس»; divider; toggle «إشارة اتجاه الصفحة» – «شريط صغير
   على حافة الشاشة في وضع ملء الشاشة: على اليمين للصفحة اليمنى، وعلى اليسار للصفحة اليسرى.»;
   color «لون الإشارة»; thickness «سمك الإشارة»; length «طول الإشارة»; opacity «شفافية الإشارة».
8. «أشرطة التقدم» / «خطان رفيعان يمتلئان من اليمين: أعلى الصفحة لتقدم السورة، وأسفلها لتقدم
   الجزء.» → toggle «شريط تقدم السورة أعلى الصفحة» – «خط رفيع فوق الصفحة يعرض موضعك داخل السورة
   التي تقرؤها.»; «لون الشريط العلوي»; «سمك الشريط العلوي»; «شفافية الشريط العلوي»; divider;
   toggle «شريط تقدم الجزء أسفل الصفحة» – «شريط رفيع ثابت في أسفل الصفحة يعرض تقدمك في الجزء
   الحالي.»; «لون الشريط السفلي»; «سمك الشريط السفلي»; «شفافية الشريط السفلي».
(Option rows under a toggle are shown regardless of the toggle state, except the note strength.)

### Tab 1 — القائمة
Panel «أزرار رأس الصفحة» / «لكل عملية: إظهارها، ومكانها المفضّل، ولونها في الشريط. إذا ضاق الشريط
بقي فيه أولاً زرّا عرض الصفحة وتوسيع القراءة ثم العلامة المرجعية، وانتقل الباقي إلى قائمة
المزيد.» → MenuLocationHint (⋮ badge + «كل عملية إمّا مخفية، أو زرّاً ملوّناً في الشريط عند توفر
المساحة، أو سطراً داخل قائمة النقاط الثلاث.»), divider, then for each action in §6.6 order: toggle
(settings icon, title, body, checked = visible); if visible → PlacementChoiceRow; if in bar and in
`barOverflow` → red note «لا يتّسع له الشريط على هذه الشاشة الآن، فهو في قائمة المزيد. انقل زرّاً
آخر إلى القائمة ليظهر في الشريط.»; if in bar → ColorChoiceRow «لونه في الشريط». Dividers between
actions. Then (Android) Ana'a settings panel.

### Tab 2 — المعلومات
1. «موضع القراءة» / «بيان مؤقت عند علامة الحزب المطبوعة في المصحف.» → toggle «إظهار الجزء والحزب»
   – «يظهر البيان أسفل علامة الحزب لمدة ٣ ثوانٍ، أو أسفل الصفحة إذا لم توجد علامة.»
2. «معلومات رأس الصفحة» / «تفاصيل السورة والجزء في السطر الهادئ أسفل الأزرار.» → toggles: «رقم
   السورة» – «إظهار الرقم قبل اسم السورة.»; «عدد آيات السورة» – «إظهار عدد الآيات بجانب اسم
   السورة.»; «تقدم السورة» – «إظهار نسبة تقدمك داخل السورة الحالية.»; «تقدم الجزء كنسبة» – «إظهار
   نسبة التقدم في الجزء الحالي.»; «تقدم الجزء بالصفحات» – «إظهار رقم الصفحة داخل الجزء، مثل
   ٨/٢١.»

### Tab 3 — التلاوة
Recitation settings (other spec).

### Tab 4 — التطبيق
1. «المحتوى الإضافي» / «كتب تُنزَّل عند الطلب وتُقرأ دون اتصال.» → ActionRow «مكتبة التفاسير» –
   «تفسير ابن كثير والطبري والبغوي وإعراب القرآن، في قائمة المصادر بنافذة التفسير، ويمكن تثبيت
   أيٍّ منها للتنقّل إليه بالسحب.» → tafsir library dialog.
2. «معلومات التطبيق» / «النسخ الاحتياطي، مصدر المصحف، الخصوصية، وطرق التواصل.» → ActionRow
   «النسخ الاحتياطي» – «حفظ التقدم والإشارات والجلسات في حسابك السحابي أو في ملف تختار مكانه.»;
   ActionRow «حول التطبيق» – «معلومات الثقة والتواصل والإصدار.»
3. Danger panel (radius 24, `errorContainer @ 0.28`, border `error @ 0.16`, padding 18): 42 pt
   circle `error @ 0.10` with DeleteForever icon; title «سجل القراءة»; body «سجل الجلسات محفوظ
   دائماً. المسح نهائي ويتطلب تأكيداً بكتابة كلمة «مسح». سجل الختمات لا يتأثر.»; full-width tonal
   button (radius 14, `error @ 0.12` / error) «مسح سجل القراءة».
   Confirm dialog: title «مسح سجل القراءة»; text «سيُحذف سجل الجلسات وتقدّم الختمة الحالية
   نهائياً. لا يمكن التراجع. سجل الختمات المحفوظة لن يتأثر.»; hint «للتأكيد، اكتب كلمة «مسح» في
   الحقل:»; text field (placeholder «مسح», error state if non-empty and not equal); confirm
   «مسح نهائي» enabled only when trimmed text == «مسح» (red); dismiss «إلغاء». Confirm →
   `clearAllStats()` (stats spec).

---

## 14. Themes

### 14.1 The six reading palettes (`ui/theme/Palette.kt`) — picker order
| id | label | paper | ink | dark | tints chrome |
|---|---|---|---|---|---|
| light | فاتح | `#FFFFFF` | `#20251F` | no | no (uses base light scheme) |
| sepia | ورقي | `#F2E4C9` | `#3A2C18` | no | yes |
| mint | أخضر هادئ | `#E4EEE2` | `#1E2E22` | no | yes |
| dark | ليلي | `#000000` | `#FFFFFF` | yes | no (uses base dark scheme) |
| brown | بنّي داكن | `#241A10` | `#E9DCC4` | yes | yes |
| navy | أزرق داكن | `#101B2B` | `#D8E4F2` | yes | yes |

Default id `light`; legacy dark id `dark`.

### 14.2 Page recolor
- **Light themes**: draw the scan unchanged, then fill the page rect with `paper` using
  **Multiply** (white → paper, black stays black, the green/gold surah ornaments keep their hue).
  `light` skips it (white). iOS: `.colorMultiply(paper)` on the `Image` is exactly this.
- **Dark themes**: monochrome luminance remap, no multiply:
  `L = 0.299R + 0.587G + 0.114B` (sRGB, 0..1), `lo = 0.12`, `k = 1/(1-lo)`,
  `out_c = ink_c + (L - lo)*k*(paper_c - ink_c)` (white → paper, ink at L≈0.12 → ink).
  As a 3×4 matrix row per channel: `[d*0.299, d*0.587, d*0.114, offset]`, `d = k*(paper_c-ink_c)`,
  `offset = ink_c - lo*d`. Precomputed (offset on 0..1 scale; Android multiplies by 255):
  - dark: R,G,B rows all `[-0.33977, -0.66705, -0.12955, +1.13636]`
  - brown: R `[-0.26249, -0.51533, -0.10008, +1.01907]`, G `[-0.25849, -0.50748, -0.09856,
    +0.96649]`, B `[-0.23984, -0.47086, -0.09144, +0.86488]`
  - navy: R `[-0.26649, -0.52317, -0.10160, +0.95401]`, G `[-0.26782, -0.52579, -0.10211,
    +1.00160]`, B `[-0.26516, -0.52056, -0.10110, +1.05544]`
  Results are clamped to 0..1. iOS: `CIColorMatrix` (rVector/gVector/bVector/biasVector) **must
  run in non-linear sRGB**: create the `CIContext` with `.workingColorSpace: NSNull()` (or
  `CGColorSpace(name: CGColorSpace.sRGB)` with `.workingFormat` and disable color management),
  otherwise the result differs. Alternatively pre-render with vImage
  (`vImageMatrixMultiply_ARGB8888`). Cache recolored pages per (page, theme).

### 14.3 App chrome colors (`Color.kt`, `Theme.kt`)
Accent roles are identical for all palettes; only neutrals are tinted (§14.4).

Base **light** scheme (used by light/sepia/mint):
primary `#276F54`, onPrimary `#FFFFFF`, primaryContainer `#DFECE4`, onPrimaryContainer `#153D2D`,
inversePrimary `#79C5A0`, secondary `#A47E36`, onSecondary `#FFFFFF`, secondaryContainer
`#F2E8CE`, onSecondaryContainer `#4E3B17`, tertiary `#5F7567`, onTertiary `#FFFFFF`,
tertiaryContainer `#E5ECE7`, onTertiaryContainer `#26382D`, background `#F8F4EA`, onBackground
`#20251F`, surface `#FFFDF8`, onSurface `#20251F`, surfaceVariant `#EEF1E9`, onSurfaceVariant
`#677068`, surfaceTint `#276F54`, inverseSurface `#2C312C`, inverseOnSurface `#F1EEE6`, error
`#A1443D`, onError `#FFFFFF`, errorContainer `#F5DEDB`, onErrorContainer `#5B1B17`, outline
`#7D857E`, outlineVariant `#DDD7CA`, scrim `#000000`, surfaceDim `#E4DED3`, surfaceBright
`#FFFDF8`, surfaceContainerLowest `#FFFFFF`, surfaceContainerLow `#FCF9F2`, surfaceContainer
`#F5F1E8`, surfaceContainerHigh `#EFEAE1`, surfaceContainerHighest `#E9E4DB`.

Base **dark** scheme (used by dark/brown/navy):
primary `#79C5A0`, onPrimary `#0C3525`, primaryContainer `#1F4B38`, onPrimaryContainer `#C6EED7`,
inversePrimary `#276F54`, secondary `#D0AE66`, onSecondary `#3C2D06`, secondaryContainer
`#51421F`, onSecondaryContainer `#EFD8A1`, tertiary `#AFC9B8`, onTertiary `#1C3528`,
tertiaryContainer `#314A3B`, onTertiaryContainer `#D0E7D7`, background `#111411`, onBackground
`#ECE9DF`, surface `#191D19`, onSurface `#ECE9DF`, surfaceVariant `#202721`, onSurfaceVariant
`#AEB6AE`, surfaceTint `#79C5A0`, inverseSurface `#E3E8E1`, inverseOnSurface `#252A25`, error
`#E58C84`, onError `#561410`, errorContainer `#752620`, onErrorContainer `#FFDAD6`, outline
`#899188`, outlineVariant `#323932`, scrim `#000000`, surfaceDim `#0F120F`, surfaceBright
`#353A35`, surfaceContainerLowest `#0C0F0C`, surfaceContainerLow `#151815`, surfaceContainer
`#191D19`, surfaceContainerHigh `#222722`, surfaceContainerHighest `#2C312C`.

Gold extras: GoldLight `#A47E36`, GoldContainerLight `#F2E8CE`, GoldDark `#D0AE66`,
GoldContainerDark `#51421F`.

Functional colors (same in all themes): BookmarkGold `#D4A017`, BookmarkViolet `#7E57C2`,
BookmarkRed `#C62828`, BookmarkTeal `#00A3B4`, Note `#8D6E63`, AyahSelection `#276F54`,
StatusRed `#E53935`, StatusGreen `#2E9E45`, StatusGold `#C28A16`, StatusBlue `#2F6FE4`,
SearchFlash `#F4511E`.

### 14.4 Chrome tinting for sepia/mint/brown/navy
`tintNeutral(c)`: `lo = dark ? paper : ink`, `hi = dark ? ink : paper`,
`l = 0.299r + 0.587g + 0.114b` of c; `out = lo + l*(hi - lo)` per channel, alpha kept. Applied to:
background, onBackground, surface, onSurface, surfaceVariant, onSurfaceVariant, surfaceDim,
surfaceBright, surfaceContainer* (5), inverseSurface, inverseOnSurface, outline, outlineVariant.
Precomputed results:

| role | sepia | mint | brown | navy |
|---|---|---|---|---|
| background | #EADCC1 | #DCE6DA | #32281D | #1F2A3A |
| onBackground | #534530 | #39483C | #D8CBB4 | #C7D2E1 |
| surface | #F1E3C8 | #E2EDE1 | #392F23 | #253140 |
| onSurface | #534530 | #39483C | #D8CBB4 | #C7D2E1 |
| surfaceVariant | #E7D9BE | #D8E2D6 | #40362A | #2C3847 |
| onSurfaceVariant | #887A63 | #728074 | #AEA28E | #9CA8B6 |
| surfaceDim | #DBCDB2 | #CBD6CA | #31271C | #1D2838 |
| surfaceBright | #F1E3C8 | #E2EDE1 | #4F4537 | #3C4757 |
| surfaceContainerLowest | #F2E4C9 | #E4EEE2 | #2F241A | #1B2636 |
| surfaceContainerLow | #EEE0C5 | #DFEADE | #362B20 | #222D3D |
| surfaceContainer | #E8DABF | #D9E4D8 | #392F23 | #253140 |
| surfaceContainerHigh | #E3D5BB | #D4DFD3 | #41362A | #2D3848 |
| surfaceContainerHighest | #DFD1B7 | #CFDACE | #483E31 | #354050 |
| inverseSurface | #5C4E39 | #425145 | #D5C9B2 | #C4D0DE |
| inverseOnSurface | #E6D8BD | #D7E1D5 | #43382C | #2F3A4A |
| outline | #988A72 | #839084 | #918674 | #7F8B99 |
| outlineVariant | #D5C7AD | #C5D0C4 | #4E4336 | #3A4655 |

(Computed with 8-bit rounding; implement the formula or use these values.)

iOS: model a `ColorScheme`-like struct `AppColors` (all roles above) injected via
`@Environment`; do not rely on system dynamic colors.

---

## 15. Typography, shapes, shared components

Fonts (bundled under `res/font`, licences in `assets/licenses/`):
- **IBM Plex Sans Arabic** Regular/Medium/SemiBold/Bold (ExtraBold maps to Bold) — every UI role.
- **Noto Naskh Arabic** Regular/Bold — long reading text only (ayah text in the ayah card, note
  mark preview, tafsir). Never for chrome.
- The Quran page itself is an image (no Quran font needed for the reader).
iOS: add the TTFs to the bundle + `UIAppFonts`; `Font.custom("IBMPlexSansArabic-SemiBold", size:)`
(check PostScript names). Disable Dynamic Type scaling only if layout breaks; prefer
`relativeTo:`.

Type scale = Material 3 defaults with the UI family (size/line height, weight):
displayLarge 57/64, displayMedium 45/52, displaySmall 36/44, headlineLarge 32/40, headlineMedium
28/36, headlineSmall 24/32, titleLarge 22/28, titleMedium 16/24 Medium, titleSmall 14/20 Medium,
bodyLarge 16/24, bodyMedium 14/20, bodySmall 12/16, labelLarge 14/20 Medium, labelMedium 12/16
Medium, labelSmall 11/16 Medium. (Regular unless stated; explicit `fontWeight` in code overrides.)
`ReadingType.bodyLarge` = Noto Naskh 20/32 Regular; `ReadingType.bodyMedium` = Noto Naskh 18/29.

Shapes: extraSmall 8, small 12, medium 16, large 20, extraLarge 24.

Shared components (`ui/components/MushafComponents.kt`):
- **MushafTopBar(title, subtitle?, onBack, actions)**: surface bg, min height 56, padding 8 h /
  4 v, back button 48 (icon 20, auto-mirrored arrow — in RTL points right; label «رجوع»); title
  titleMedium SemiBold 1 line; subtitle labelMedium onSurfaceVariant; trailing actions; bottom
  hairline `outlineVariant`. Respects the top safe area.
- **MushafPanel**: radius 20, surface, 1 pt outlineVariant border, padding 16, no shadow.
- **MushafIconBadge**: 36 (icon 18) or 32 (icon 16), radius 10, `primaryContainer` bg, primary icon.
- **MushafSectionHeader**, **MushafSoftDivider** (outlineVariant, vertical padding 10 default).
- **MushafSegmentedTabs**: container `surfaceVariant` radius 16 padding 4 spacing 4; each tab
  min height 44 radius 12; selected = surface fill + 1 pt outlineVariant border + primary content,
  SemiBold; unselected transparent onSurfaceVariant; label labelLarge padding 8/9 (or icon 22).
- **MushafNavigationRow(title, meta, supporting?, selected, trailing?)**: min height 64, padding
  12, spacing 11; selected → bg `primaryContainer @ 0.58`, a 3×34 primary pill at the start, title
  SemiBold primary; title bodyLarge; meta labelMedium onSurfaceVariant at the end; supporting
  2 lines; bottom divider.

---

## 16. Index screen (IndexScreen.kt)

- Top bar «الفهرس» with trailing ⓘ (48, icon 20, «حول التطبيق») → About.
- Segmented tabs «السور» | «الأجزاء» (padding 12 h / 10 v), initial tab from the caller (surah chip
  → 0, juz chip → 1, index action → 0).
- While data isn't loaded: centred «جارٍ التحميل…» (onSurfaceVariant).
- Surah rows (114): title `{n}.  سورة {name} ({count} آية)` (note two spaces after the dot), meta
  `صفحة {firstPage}`, trailing ⓘ (40, icon 20, primary, label `عن سورة {name}`) → surah card
  sheet (other spec). Row tap → close index, jump to firstPage.
- Juz rows (30): title `الجزء {n} ({count} آية)`, meta `صفحة {firstPage}` (real juz starts from
  the JSON, e.g. juz 7 → 121). Tap → jump.
- Current row = last entry with `firstPage <= currentPage`, shown `selected`. On open / tab switch
  / data load, scroll so the current row is second from the top (`scrollTo(index-1)`).
- iOS: `ScrollViewReader` + `List`/`LazyVStack`, `scrollTo(id, anchor: .top)` on the previous id.

---

## 17. Feature guide and "what's new" (FeatureGuide.kt)

- Guides live on the web, not in the app: hub `https://zahmee.github.io/quran/features/`; page =
  `HUB + "{slug}.html"` + optional `#section`; what's new `HUB + "whats-new.html"`. Opened in the
  external browser; failure toast «تعذّر فتح الشرح: لا يوجد على الجهاز متصفح يفتح الروابط.»
  iOS: `openURL` (or `SFSafariViewController`). Note the guides show Android recordings; an iOS
  build may want its own hub or keep this one.
- Entry points: More menu «دليل الميزات», About panel «دليل الميزات», what's-new dialog.
- Relevant guide content (docs/features): *fullscreen* (hide header, draggable page-number button,
  its settings, page-side marker), *customize* (six themes; fill vs. whole page remembered per
  narrow/wide screen; horizontal or vertical paging; single-row header on landscape/wide; edge
  margin; bar vs. More placement with overflow warning), *page-side* (odd right / even left,
  badge leaf, edge marker in full screen only), *ayah* (long press, six actions, the gap-between-
  lines picking rule), *library* (downloadable tafsir books: Ibn Kathir, Tabari, Baghawi, I'rab;
  Qurtubi 5.2 MB, Fath al-Qadir 3.2 MB, Tahrir 7.6 MB; resumable, verified, honours mobile-data
  choice, delete/update in library, pinnable as source tab).
- **What's new dialog**: shown once when `whats_new_seen < WhatsNew.RELEASE` (68) **and** the app
  was updated (not fresh install; fresh install marks it seen silently). Title «ما الجديد في هذا
  الإصدار»; scrollable list (dividers between): title (titleSmall Bold), body (bodyMedium), text
  button «شاهد الشرح» → guide page. Confirm «حسنًا» (marks seen), dismiss button «كل الشروحات»
  → hub. Current items (both Ana'a-related, slug `anaa`): «آناء من قائمة نتلو» – «إن كان تطبيق آناء
  على جهازك فافتحه من قائمة «المزيد» مباشرة على المسبحة أو مواقيت الصلاة.»; «اختر اختصاراتك» –
  «من الإعدادات ← القائمة ← آناء: المسبحة والصلاة والأذكار والتقويم والقبلة واليوم.» For the iOS
  first release, replace items or skip the dialog (no previous iOS version to compare against).

---

## 18. About screen (AboutScreen.kt)

Full screen, top bar «حول التطبيق», scroll, padding 16, spacing 16. Panels in order:
1. **Identity** (radius 28, `primary @ 0.08`, border `primary @ 0.14`, padding 20/22, spacing 18):
   app icon 68 (radius 18); «نتلو» headlineSmall Bold; `الإصدار {versionName}` (fallback «تطبيق
   مصحف للقراءة اليومية») bodyMedium onSurfaceVariant; chips «مجاني», «بلا إعلانات», «قراءة
   هادئة» (pill, `surface @ 0.82`, border `primary @ 0.12`, labelLarge SemiBold primary, padding
   12/6).
2. **دليل الميزات** — «شرح كل ميزة بمقطع قصير من التطبيق نفسه: كيف تصل إليها وكيف تستعملها، وما
   الجديد في كل إصدار.» button «افتح دليل الميزات» → hub.
3. **التحديثات** (Android Play in-app update; states: «جارٍ التحقق…», «أنت على أحدث إصدار.»,
   «يتوفّر إصدار أحدث في المتجر.», «جارٍ التنزيل… N٪», «التحديث جاهز، أعد التشغيل لتثبيته.»,
   failure texts, idle «يتحقق التطبيق من التحديثات تلقائياً مرة كل يوم، ويمكنك التحقق الآن.»;
   buttons «التحقق من وجود تحديث» / «تنزيل التحديث» / «إعادة التشغيل والتثبيت» / «إعادة المحاولة»,
   and «فتح صفحة التطبيق في المتجر»). iOS: drop the in-app update flow; keep only a button
   «فتح صفحة التطبيق في المتجر» → App Store URL (optionally an iTunes lookup version check).
4. **النسخ الاحتياطي** — «تُحفظ قراءتك وإحصاءاتك وختماتك على جهازك وحده، فلا يستعيدها أحد عنك.
   احفظ نسخة قبل تغيير الجهاز أو حذف التطبيق، واسترجعها بعد التثبيت.» button «النسخ الاحتياطي
   والاسترجاع» → close About, open Backup.
5. **الثقة والشفافية**: rows (36 badge + title bodyLarge SemiBold + body bodyMedium): «مجاني
   بالكامل» – «بلا رسوم، بلا اشتراكات، وبلا إعلانات.»; «خصوصيتك على جهازك» – «لا يجمع التطبيق
   بيانات شخصية. تبقى إحصائيات القراءة وتقدّم الختمة محفوظة محلياً.»; «مصمم للقراءة» – «واجهة
   هادئة تركّز على صفحة المصحف وتقلّل المشتتات.» (soft dividers, padding 12).
6. **المصادر والتراخيص** — «مصدر كل ما يستخدمه التطبيق: صفحات المصحف والنص والتفاسير والتلاوة
   والخطوط والمكتبات.» button «عرض المصادر والتراخيص» → Sources (full-screen dialog, §19).
7. **الجهة المطوّرة** — body «تطبيق نتلو من تطوير مؤسسة إبداع التطوير والبرمجة لتقنية المعلومات
   (CDIT)، مؤسسة سعودية متخصصة في تطوير البرمجيات وحلول الأعمال الرقمية من خميس مشيط.»; line
   «السجل التجاري: 5855353571» (labelLarge onSurfaceVariant); button «زيارة موقع CDIT الرسمي» →
   `https://cdit.co`.
8. **من تطبيقاتنا** — Ana'a icon 68, «آناء» headlineSmall Bold, «أذكار يومية ومسبحة»; «أذكار
   الصباح والمساء والنوم وما بعد الصلاة، وكتاب حصن المسلم، ومسبحة شخصية تحفظ عدّاداتك وتقدّمك.»;
   «يعمل دون إنترنت، بلا إعلانات أو اشتراكات، والحساب اختياري للنسخ السحابي فقط.»; button
   «تحميل آناء من متجر قوقل» → Play Store (`com.sakinah.tasbih`). iOS: change to the App Store
   link and text (e.g. «تحميل آناء من App Store») if an iOS Ana'a exists; else hide this panel.
9. **تواصل معنا** — «نسعد باستقبال الملاحظات الفنية والاقتراحات التي تساعدنا على تحسين التطبيق.»
   buttons: «تواصل عبر واتساب» → `https://wa.me/966502010911`; «إرسال بريد إلكتروني» →
   `mailto:info@cdit.co` subject «ملاحظات حول تطبيق نتلو»; «صفحة التواصل الرسمية» →
   `https://cdit.co/contact.html`.
Action buttons: full-width tonal, radius 14, `primary @ 0.12` / primary, icon 18 + 8 + SemiBold.

---

## 19. Sources & licences screen (SourcesScreen.kt) — copy verbatim

Opened as a full-screen dialog (because it can be opened over the explanation sheet too). Top bar
«المصادر والتراخيص». Intro: «مصدر كل ما يستخدمه التطبيق. ولا تشمل رخصة شفرة التطبيق شيئاً من هذه
المواد؛ فلكل منها شروط مصدره.» Then one panel per group (section header with icon, entries with
title titleSmall SemiBold, body bodySmall onSurfaceVariant, and link buttons with an "open in new"
icon 15). Licence names inside bodies use no-break spaces (` `) so they don't wrap.

Constants: COMPLEX = «مجمع الملك فهد لطباعة المصحف الشريف»; CENTER = «مركز تفسير للدراسات
القرآنية» (`https://tafsir.net`); licence «CC BY 4.0» (`https://creativecommons.org/licenses/by/4.0/`).
Links: «موقع المجمع» `https://qurancomplex.gov.sa/quran-dev/`; «موقع مركز تفسير»
`https://tafsir.net`; «نص رخصة CC BY 4.0»; «نص رخصة Apache 2.0»
`https://www.apache.org/licenses/LICENSE-2.0`.

Groups and entries (bodies verbatim; `{CENTER}`/`{COMPLEX}` substituted, `{CC}` = «CC BY 4.0»):

**المصحف** (verified icon)
- «صفحات المصحف» — «نسخة من مصحف المدينة المنورة الصادر عن {COMPLEX}.» [موقع المجمع]
- «نص الآيات وتقسيمها» — «نص الآيات بالرسم العثماني المستخدم في البحث والنسخ، وأسماء السور وتقسيم
  الآيات، من واجهة Quran.com البرمجية (الإصدار الرابع). أما مواضع الآيات على الصفحات فأُعدّت لهذا
  التطبيق على صوره.» [«موقع Quran.com» https://quran.com]

**التفسير ومعاني الكلمات** (book icon)
- «تفسير السعدي» — ««تيسير الكريم الرحمن في تفسير كلام المنان» لعبد الرحمن بن ناصر السعدي، من قاعدة
  بيانات {CENTER}، برخصة المشاع الإبداعي {CC}.\n\nوقد عُدّل: جُمعت الآيات في مقاطع، وحُذف المكرر
  وعلامات العمل، وصُححت أخطاء نسخ يسيرة، وعُرض نص الآيات من مصحف التطبيق، وأُظهر بعض حواشي المحقق
  فقط.\n\nوأُضيفت أربع تكملات من موسوعة القرآن الكريم، الإصدار 1.0.0، موسومة في مواضعها: البقرة ١٠١
  و١٤٣ و١٨١، والنساء ١١٧. ومنها أيضاً تقسيم الآيات إلى مقاطع.» [موقع مركز تفسير] [نص رخصة CC BY 4.0]
  [«موسوعة القرآن الكريم» https://quranenc.com]
- «المختصر في تفسير القرآن الكريم» — «من قاعدة بيانات {CENTER}، برخصة المشاع الإبداعي {CC}.\n\nوقد
  عُدّل: أُبرزت الكلمات المفسَّرة بدل علاماتها، وأُصلحت علامات مختلة في مواضع يسيرة، ولم تُغيَّر
  كلماته.» [مركز] [CC]
- «التفسير الميسر» — «الإصدار 3.0، من إصدارات {COMPLEX}.» [المجمع]
- «معاني الكلمات» — ««الميسر في غريب القرآن الكريم»، الطبعة الثانية، من إصدارات {COMPLEX}.» [المجمع]
- «أسباب النزول» — «لمئتي آية، من قاعدة بيانات {CENTER}، برخصة المشاع الإبداعي {CC}. ولا تذكر
  القاعدة الكتاب الذي نُقلت منه.\n\nوقد عُدّل: حُذفت الوسوم وأكثر حواشي المحقق وأُبقي تخريج
  الأحاديث، وحُذف صفّان مكرران منسوبان إلى غير آيتهما.» [مركز] [CC]
- «البحث بالجذر» — «جذور كلمات القرآن مأخوذة من صرف الكلمات في قاعدة بيانات {CENTER}، برخصة المشاع
  الإبداعي {CC}.\n\nوقد عُدّل: عُدّ جذرًا ما سمّاه صرف الكلمة مادتها، فخرجت الأدوات والضمائر وفواتح
  السور، وقُسمت الكلمة التي يكتبها المصحف كلمة واحدة على جزأيها، وحُسبت أعداد المواضع من البيانات،
  وجُمعت صيغ الكلمة التي لا تختلف إلا بحرف عطف أو جر أو بأداة التعريف.» [مركز] [CC]
- «التجويد» — «ملاحظة لكل آية في أحكام تلاوتها، من قاعدة بيانات {CENTER}، برخصة المشاع الإبداعي
  {CC}. ولا تذكر القاعدة الكتاب الذي نُقلت منه.\n\nوقد عُدّل: وُصلت أسطر الطبعة المقطوعة وسط الجمل،
  وحُذفت فاصلة أو نقطتان في أول بعض الملاحظات، وجُمعت الآيات التي كررت القاعدة ملاحظتها الواحدة تحت
  كل منها، وصارت أرقام القوائم التي سقطت نقاطًا، وحُذفت حواشي الطبعة وعلامات سقط ما فيها، وأُعيدت
  علامتا التنوين في موضع، وأُصلح قوس مختلف الطرفين حول بعض الكلمات القرآنية.» [مركز] [CC]
- «فوائد الصفحة» — «الفوائد التي يستخلصها «المختصر في تفسير القرآن الكريم» من آيات كل صفحة من صفحات
  المصحف، من قاعدة بيانات {CENTER}، برخصة المشاع الإبداعي {CC}. ولم يُغيَّر نصها.» [مركز] [CC]
- «عن السورة» — «مكان نزول السورة وترتيبه، وطبقتها في الطول، وسجداتها، ومقصدها، وفصول في أسمائها
  ونزولها وفضائلها وعدد آياتها، وإحصاءات منها مطلعها وعدد كلماتها وحروفها، من قاعدة بيانات {CENTER}،
  برخصة المشاع الإبداعي {CC}.\n\nوقد عُدّل: حُذفت الوسوم وأكثر حواشي المحقق وأُبقي تخريج الأحاديث،
  وأُغلقت حواشٍ لم تُغلق في المصدر، وأُعيدت حاشيتان نقلتهما الطبعة إلى الصفحة التالية إلى موضعهما،
  ووُسمت سبعة فصول قُطع نصها في المصدر. وتُرك عدٌّ ثانٍ للآيات أدقّ من أن يفيد القارئ.» [مركز] [CC]

**مكتبة التفاسير** (download icon)
- «تفسير ابن كثير، وتفسير الطبري، وتفسير البغوي، وإعراب القرآن» — ««تفسير القرآن العظيم» لابن كثير،
  و«جامع البيان عن تأويل آي القرآن» للطبري، و«معالم التنزيل» للبغوي، و«إعراب القرآن الكريم»، من
  قاعدة بيانات {CENTER}، برخصة المشاع الإبداعي {CC}. لا تُضمَّن في التطبيق، بل تُنزَّل حين تطلبها من
  مكتبة التفاسير، من مستودع التطبيق على GitHub.\n\nوقد عُدّل: حُذفت الوسوم وعلامات العمل وأكثر حواشي
  المحقق، وأُبقيت التصحيحات وتخريج الأحاديث، وجُمعت الآيات التي كررت القاعدة شرحها الواحد تحت كل
  منها، وأُغلقت حواشٍ لم تُغلق في المصدر، ووُسمت ثمانية مواضع قُطع نصها في المصدر. وقائمة التصحيحات
  كاملة منشورة مع الكتب.» [مركز] [CC] [«قائمة التصحيحات»
  https://github.com/zahmee/natlu-data/blob/main/CORRECTIONS.md]
- «تفسير القرطبي، وفتح القدير، والتحرير والتنوير» — ««الجامع لأحكام القرآن» للقرطبي، و«فتح القدير»
  للشوكاني، و«التحرير والتنوير» لمحمد الطاهر ابن عاشور، من مشروع OpenITI (الإصدار 2025.1.9) نقلًا عن
  موقع التفاسير altafsir.com، برخصة المشاع الإبداعي CC BY-NC-SA 4.0: يُنسب إلى مصدره، ولا يُستعمل
  استعمالًا تجاريًا، وما بُني عليه يُنشر بالرخصة نفسها. والتطبيق مجاني بلا إعلانات ولا مزايا مدفوعة.
  تُنزَّل حين تطلبها من مكتبة التفاسير.\n\nوقد عُدّل: وُصلت أسطر الطبعة المقطوعة، وحُذفت علامات
  التقسيم التي يضعها المشروع، ووُضعت الآيات المقتبسة بين قوسين مع موضعها. ولا يتضمن المصدر شرح الآية
  ٥٦ من الأحزاب في تفسير القرطبي، فوُضعت في موضعها عبارة تبيّن ذلك.» [«مشروع OpenITI»
  https://doi.org/10.5281/zenodo.3082463] [«نص رخصة CC BY-NC-SA 4.0»
  https://creativecommons.org/licenses/by-nc-sa/4.0/] [«موقع التفاسير» https://www.altafsir.com]

**التلاوة** (headphones icon)
- «التلاوات ومواضع الآيات فيها» — «من موقع MP3Quran، تُجلب حين تشغّلها أو تنزّلها. وحقوق التلاوات
  لأصحابها.» [«موقع MP3Quran» https://www.mp3quran.net]

**الخطوط** (text-fields icon)
- «IBM Plex Sans Arabic و Noto Naskh Arabic» — «خط الواجهة وخط قراءة التفسير، وكلاهما برخصة الخطوط
  المفتوحة SIL OFL 1.1.» [«نص رخصة OFL» https://openfontlicense.org]

**المكتبات والخدمات** (code icon)
- «مكتبات مفتوحة المصدر» — Android text: «Kotlin و Compose و Room و DataStore و WorkManager و Media3
  و Material 3 وأيقوناته و Coil، وكلها برخصة Apache 2.0.» [Apache]. **iOS: rewrite** to list the
  libraries actually used (e.g. Swift/SwiftUI are Apple's; list any SPM packages and their
  licences).
- «خدمات Google» — «Firebase لحساب النسخ السحابي وحفظ نسخه، ويعمل فقط إن أنشأت حساباً أو سجّلت
  الدخول. و Google Play لفحص التحديثات وتنزيلها.» [«موقع Firebase» https://firebase.google.com]
  **iOS:** drop the Google Play sentence; keep Firebase only if the iOS app uses it.
- «التقويم الهجري» — «تقويم أم القرى كما يوفّره نظام Android نفسه.» **iOS:** «… كما يوفّره نظام
  iOS نفسه.» (`Calendar(identifier: .islamicUmmAlQura)`).

Credit one-liners used elsewhere (explanation/share specs): e.g. `MUYASSAR_CREDIT` «المصدر: التفسير
الميسر، الإصدار 3.0 — مجمع الملك فهد لطباعة المصحف الشريف.», `GHARIB_CREDIT` «المصدر: الميسر في
غريب القرآن الكريم، الطبعة الثانية — مجمع الملك فهد لطباعة المصحف الشريف.», and the
`CenterAttribution.*_CREDIT` strings in `SourcesScreen.kt`.

---

## 20. Utilities and small strings

- Arabic digits: map `0-9` → `٠١٢٣٤٥٦٧٨٩` on the decimal string (no grouping). Percent sign used
  is `٪` (U+066A), appended without space after the number.
- Separator in places: ` • ` (ayah card / range label), ` · ` (header position, bookmark lines).
- Reference brackets `﴿ … ﴾` in copied text.
- Common labels: «رجوع», «إغلاق», «إعدادات», «المزيد», «المظهر», «اذهب», «إلغاء», «حسنًا».

---

## 21. Android-only behaviour and iOS equivalents

| Android | iOS suggestion |
|---|---|
| Immersive system bars, transient by swipe | `.statusBarHidden(true)` + `.persistentSystemOverlays(.hidden)` |
| `FLAG_KEEP_SCREEN_ON` | `UIApplication.shared.isIdleTimerDisabled` |
| Launch window color via values/values-night | Launch screen color asset (light/dark) |
| `setApplicationNightMode` | `.preferredColorScheme` |
| Display cutout / punch-hole clearance, camera band | Safe-area insets; Dynamic Island ears for the two-row top strip |
| Rounded-corner radius (API 31) for `edge_margin=auto` | no API → constant (≈8 pt) or 0; keep manual steps |
| Window width ≥600 dp = wide; foldables fold/unfold | `horizontalSizeClass == .regular` or width ≥600 pt; iPad split view/rotation |
| HorizontalPager in RTL | UIPageViewController `.forceRightToLeft` or paging ScrollView + RTL env |
| Coil AsyncImage from assets | `UIImage(contentsOfFile:)` WebP + NSCache, async decode |
| ColorMatrix ColorFilter | CIColorMatrix in non-linear sRGB, or vImage; `.colorMultiply` for light |
| BlendMode.Multiply/Screen in Canvas | SwiftUI `GraphicsContext.blendMode` / `.blendMode()` + `.compositingGroup()` |
| Material DropdownMenu | `Menu` |
| AlertDialog | `.alert` / custom sheet |
| Toast | custom transient capsule overlay |
| Popup (ayah card) | ZStack overlay with tap-outside catcher |
| BackHandler | close buttons, swipe-to-dismiss; optional edge-swipe |
| Clipboard ClipData | `UIPasteboard.general.string` |
| `Intent.ACTION_VIEW` / mailto / wa.me | `openURL` |
| Play in-app updates (`AppUpdateController`, `UpdateBanner`) | Omit; App Store link only |
| Ana'a integration (package queries, intents, settings panel, More-menu items) | Omit, or URL scheme if an iOS Ana'a exists |
| DataStore Preferences | `UserDefaults` with the same keys |
| Haptic `TextHandleMove` | `UISelectionFeedbackGenerator` / `.sensoryFeedback(.selection)` |
| `runBlocking` read of settings before first frame | read `UserDefaults` synchronously in the store's init |
| Material Icons | SF Symbols (see §6.6) |
| `LocalWindowInfo.isWindowFocused` (dialogs from other apps) | `scenePhase == .active` |
