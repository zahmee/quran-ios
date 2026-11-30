# 03 — Recitation (audio) and Sharing: porting spec

Source of truth (read-only Android repo, `A/` = `/Users/zahmee/Documents/quran_android/mushaf_app/app/src/main`):

| Area | Android files |
|---|---|
| Models, JSON, repeat planner | `A/java/com/mushaf/reader/data/recitation/{RecitationModels,RecitationRepository,RecitationQuality,RepeatPlan,ByteSize}.kt` |
| Player, cache, downloads, mobile data | `A/java/com/mushaf/reader/recitation/{RecitationController,RecitationService,RecitationStorage,RecitationDownloads,RecitationDownloadService,MobileData}.kt` |
| UI | `A/java/com/mushaf/reader/reader/{RecitationBar,RecitationSettings,ReaderScreen(l.130-140, 295-330),ReaderOverlays(l.55-75, 300-360),AyahActionCard(l.455-500)}.kt` |
| Share | `A/java/com/mushaf/reader/share/*.kt`, `A/java/com/mushaf/reader/reader/{ShareImageSheet,ShareAudio,ShareVideo,AyahRangePicker}.kt` |
| Tests to port 1:1 | `mushaf_app/app/src/test/java/com/mushaf/reader/data/recitation/{RecitationModelsTest,RepeatPlanTest}.kt`, `.../share/{AudioClipsTest,AyahSpanTest,InkOwnershipTest,SurahHeadersTest,VideoPlanTest}.kt` |
| User docs | `docs/features/{listen,offline-audio,memorize,share}.html` (behaviour "matches 0.23.0") |

All user-visible strings are Arabic, RTL, Arabic-Indic digits (`toArabicDigits()`: `0-9 → ٠-٩`, `.` → `٫`). Strings below are exact; copy them byte-for-byte.

---

## Part A — Recitation

### A1. MP3Quran API (v3)

Base: `https://www.mp3quran.net/api/v3`

Every request: `Accept: application/json`, `User-Agent: Natlu (iOS)` (Android sends `Natlu (Android)`), connect timeout 15 s, read timeout 20 s. Non-200 → error.

**1. Reciter list (reads with ayah timing)** — `GET {base}/ayat_timing/reads`

Response: JSON array. Fields used:
```json
[{"id":123,"name":"مشاري العفاسي","rewaya":"حفص عن عاصم",
  "folder_url":"https://cdn.mp3quran.net/audio/alafasy/r1/","soar_count":114,"soar_link":"…"}]
```
Parse rules (`RecitationJson.parseReciters`):
- skip non-object entries; `id = optInt("id",0)`, `name = trim`, `folder_url = trim`;
- drop if `id <= 0`, `name` empty, or `folder_url` does not start with `https://`;
- append `/` to `folder_url` if missing;
- `rewaya` trimmed (may be empty), `surahCount = soar_count` (default 0);
- de-duplicate by `id`, first wins.

`Reciter.complete = surahCount >= 114`. Surah file URL: `folderUrl + String(format:"%03d", surah) + ".mp3"` (e.g. `…/alafasy/r1/002.mp3`).

**2. Ayah timing table** — `GET {base}/ayat_timing?surah={S}&read={reciterId}`

Response: array of `{"ayah":1,"start_time":6420,"end_time":11120}` (milliseconds into the surah file). Parse rules (`parseTiming`):
- skip entries with `ayah < 0`, `start_time < 0`, or `end_time < start_time` (missing → -1);
- de-duplicate by `ayah` (first wins); sort by `start_time`;
- an `ayah: 0` row (isti'adha/basmala intro) is kept for lookups, never reported as an ayah;
- **throw** if no row with `ayah >= 1` (so an error page is never cached).

`SurahTiming` API (port exactly, tests exist):
- `ayahAt(posMs)`: last row with `start <= pos` (rows sorted), returns its ayah if `>= 1`, else nil. Boundary belongs to the ayah starting there; past the end stays on last ayah.
- `startOf(ayah)`: **ayah 1 → 0** (so the opening is heard in continuous play); others → row start.
- `endOf(ayah)` → row end.

`AyahSteps.next/previous` cross surah boundaries using the standard ayah counts; nil at 1:1 / 114:6.

**Quality filter** (`RecitationQuality.HIDDEN`, ids hidden from the list; keep the map verbatim):
`62, 259` (variable bitrate); `67, 74, 88, 119, 120, 122, 134, 288, 300` (ayah starts miss). `usable = complete && id ∉ HIDDEN`.

**List ordering**: usable reciters, `rewaya == "حفص عن عاصم"` first, then by name with an Arabic collator (`Locale("ar")`; on iOS `name.compare(other, locale: Locale(identifier:"ar"))`). Keep a map `id → name` of **all** reciters (hidden too) for naming old downloads.

**Default reciter**: `DEFAULT_RECITER_ID = 123` (Mishary Alafasy, Hafs). Selection order: saved id → 123 → first in list → error `LIST_ERROR`.

### A2. Metadata caching

Root: Android `filesDir/recitation/`. iOS: `Application Support/recitation/` (set `isExcludedFromBackup = true`).

| File | Policy |
|---|---|
| `reads.json` (raw body) | Fresh for 7 days (`LIST_MAX_AGE_MS = 7*24*3600*1000`, by file mtime). If fresh and not forced → use cache. Else fetch; if parse yields empty → error; on any fetch error fall back to cache, else throw. |
| `timing/{reciterId}/{SSS}.json` (raw body) | Fetched once, kept forever (recordings never change). Cached copy that fails to parse → refetch. Write only after successful parse. |

Writes are atomic (`.tmp` then rename) — use `Data.write(to:options:.atomic)`.
Metadata (list + tables) is fetched on **any** network; mobile-data policy applies only to audio.
In-memory: controller keeps `[ (reciterId,surah) : SurahTiming ]` and de-dups concurrent loads (`loadTimingLater`). Prefetch the next surah's table when the current ayah `>= ayahCount(surah) - 2`.

### A3. Audio: streaming, partial fetch, cache

Android model (`RecitationStorage`):
- One **byte-range cache** (`SimpleCache` at `filesDir/recitation/audio`, never evicts by itself) shared by playback and downloads. Whatever bytes were heard are kept, so a re-heard/repeated ayah is not fetched again; downloaded surahs are the same cache entries, fully populated.
- Files are CBR MP3 (verified); ExoPlayer uses constant-bitrate seeking, so seeking to an ayah = HTTP `Range:` request from that byte offset. Starting mid-Baqarah downloads only from that point.
- Playback data source: cache first, network only for missing spans, wrapped in `MeteredGuard` that throws `MobileDataBlockedException` on `open()` when policy blocks streaming.
- Auto cache ("from listening only", i.e. cache keys not belonging to a download) is trimmed to `AUTO_LIMIT_BYTES = 500 MiB`, least-recently-touched resource first, only when nothing is playing (on foreground with empty playlist). "Clear" trims to 0.

**iOS design**:
- `AVPlayer`/`AVQueuePlayer` with `AVURLAsset` using a **custom URL scheme + `AVAssetResourceLoaderDelegate`** (`natlu-audio://…`) that serves requested byte ranges from a sparse local cache file (`Library/Caches/recitation/stream/{reciterId}/{SSS}.mp3` + a JSON/plist span index `{contentLength, spans:[[start,end]], lastTouch}`) and fills gaps with `URLSession` `Range` requests. Fill `contentInformationRequest` (`contentType = "public.mp3"`, `contentLength`, `isByteRangeAccessSupported = true`). This is the equivalent of `CacheDataSource`.
- If a fully downloaded file exists (A5), play the local `file://` URL directly (no loader).
- Minimum viable fallback (acceptable for v1 if the loader slips): play the remote https URL directly (AVPlayer does range requests itself) — loses "heard once = offline", keep downloads.
- Accurate ayah seeks: `seek(to:toleranceBefore:.zero,toleranceAfter:.zero)`. Do **not** set `AVURLAssetPreferPreciseDurationAndTimingKey` on remote assets (forces full-file scan); CBR makes the estimate exact. Verify by ear on Alafasy 2:255.
- Mobile-data guard: in the loader, before any network request, check policy (A4) and fail the loading request with a dedicated `MobileDataBlockedError`; additionally set `URLRequest.allowsExpensiveNetworkAccess = (policy == .allow)` and `allowsConstrainedNetworkAccess` likewise.
- Auto cache trim: sum sizes of `stream/` entries not in the downloads set; delete oldest `lastTouch` first until `<= 500 MiB`. Run on `scenePhase == .active` when nothing is loaded.
- Note: in iOS the stream cache and downloads are separate folders (Android shares one cache). "On device" size = downloads + stream cache; "from listening only" = stream cache. When a surah download completes, delete its stream-cache file.

### A4. Mobile-data option

`MobileDataPolicy`: `ask` (default, id `"ask"`), `allow` (`"allow"`), `wifi` (`"wifi"`). Stored device-local, never in backups (Android: SharedPreferences `recitation/mobile_data`). iOS: `UserDefaults` key `recitation.mobile_data` (exclude from any backup/sync export).

- `isMetered`: there *is* a network and it is expensive. iOS: `NWPathMonitor` → `path.status == .satisfied && (path.isExpensive || path.isConstrained)`. Offline must read as offline, not "mobile data".
- `blocksStreaming = policy != .allow && isMetered`.
- Before starting any play (`mayStream(reciter, surah)`): not metered → OK; whole surah file on device → OK; else by policy: `allow` → OK; `wifi` → set error `WIFI_ONLY_ERROR`, stop buffering; `ask` → show prompt and await:
  - Title `بيانات الجوال`; text `أنت متصل ببيانات الجوال. تستهلك التلاوة نحو ميغابايت في الدقيقة، وما سُمع من قبل لا يُحمَّل مرة أخرى. يمكنك تغيير هذا من الإعدادات.`
  - Confirm `استخدم بيانات الجوال` → save `allow`; dismiss button `الشبكة اللاسلكية فقط` → save `wifi` (then error shown); tap outside → "not now": `close()` the recitation, policy unchanged.
  - A new prompt cancels a pending one (completes it with nil).
  - After saving, re-apply download requirements (A5).
- Downloads: wait for non-expensive network unless `allow`.
- Settings row (Recitation tab, panel `بيانات الجوال`): hint `التلاوة نحو ميغابايت في الدقيقة. ما سُمع أو نُزِّل لا يُحمَّل مرة أخرى.`, menu choices `اسأل أول مرة` / `مسموح` / `الشبكة اللاسلكية فقط`.

### A5. Downloads (surah / juz / whole mushaf / picked surahs)

Unit = one whole surah file per (reciter, surah). Download id `"{reciterId}:{surah}"`.

Android: Media3 `DownloadManager` + foreground `DownloadService` (notification channel `recitation_downloads`, name `تنزيل التلاوة`, id 2001, title `تنزيل التلاوة`), `maxParallelDownloads = 2`, requirements `NETWORK_UNMETERED` unless policy `allow`; WorkManager restarts when network returns.

**iOS**: `URLSession(configuration: .background(withIdentifier: "<bundleId>.recitation-downloads"))`, `httpMaximumConnectionsPerHost = 2`, `sessionSendsLaunchEvents = true`, `isDiscretionary = false`. Per task `URLRequest.allowsExpensiveNetworkAccess = (policy == .allow)` and `allowsConstrainedNetworkAccess` same (tasks then wait automatically until Wi-Fi). On policy change: cancel pending tasks `byProducingResumeData`, re-create with new request flags. Handle `application(_:handleEventsForBackgroundURLSession:)`. Progress UI is in-app (no notification needed; iOS has no download notification equivalent — optional local notification on completion is not required).
- Persist a download index (JSON in `Application Support/recitation/downloads.json`): `[{reciterId, surah, url, status, bytes, totalBytes}]`.
- Destination: `Application Support/recitation/audio/{reciterId}/{SSS}.mp3`, `isExcludedFromBackup = true`. Move the temp file in `didFinishDownloadingTo` synchronously.
- `Status` enum (map from task state): `DONE, DOWNLOADING, QUEUED, RESTARTING, STOPPED, REMOVING, FAILED`. `pending = QUEUED|DOWNLOADING|RESTARTING`. `percent` 0..100 or negative unknown.
- `download(reciter, surahs)`: skip surahs already done or pending; enqueue the rest; **also fetch the timing tables** for every requested surah (failures ignored) so offline start-at-ayah works.
- `remove(item)`, `removeReciter(id)` (all of that reciter's items).
- `waitingForNetwork = any pending && requirements not met` (iOS: pending tasks exist and path is expensive while policy ≠ allow, or no network).
- UI refresh: while settings tab visible and something pending, tick every 1 s.

Entry points (Settings → «التلاوة» tab, panel `التنزيل للاستماع دون اتصال`, subtitle `بصوت {name}`):
- `تنزيل سورة {surahName}` — the current page's first surah.
- `تنزيل الجزء {juz}` — surahs = distinct surahs of all ayahs on pages `[firstPage(juz), firstPage(juz+1))` (whole surahs; hint `يشمل السور التي فيه كاملة، فالتلاوة ملف لكل سورة.`).
- `تنزيل المصحف كاملاً` → confirm dialog: title `تنزيل المصحف كاملاً`, text `ستُنزَّل ١١٤ سورة بصوت {name}. قد يتجاوز الحجم غيغابايتاً واحداً، فيُفضّل التنزيل عبر شبكة لاسلكية.`, buttons `تنزيل` / `إلغاء`.
- `اختيار سور للتنزيل` → picker sheet (title `اختيار سور للتنزيل`, hint `بصوت {name}. ما نُزِّل من قبل مُعلَّم ولا يُنزَّل مرة أخرى.`, search placeholder `ابحث باسم السورة أو رقمها` — normalized Arabic name contains, or exact number in Latin or Arabic-Indic digits; buttons `تحديد الكل` (`تحديد النتائج` when a query is typed) and `إلغاء التحديد`; selection persists across searches; rows `{n}. سورة {name}` with subtitle `{count} آية` / `منزّلة • {size}` / status; done/pending rows show an icon instead of a checkbox; bottom button `اختر سوراً للتنزيل` (disabled) or `تنزيل {surahsLabel(n)}`).
- Waiting text (error colour, cloud-off icon): policy allow → `التنزيلات تنتظر الاتصال بالإنترنت.`, else `التنزيلات تنتظر الاتصال بشبكة لاسلكية. يمكنك السماح ببيانات الجوال أدناه.`

Storage panel: header `على الجهاز: {formatByteSize(total)}`, subtitle `منها من الاستماع وحده: {auto}. يُحتفظ بأحدث ما سُمع حتى ٥٠٠ ميغابايت.`; button `مسح ما حُفظ من الاستماع` (only if auto > 0) → dialog title same, text `يُحذف الصوت المحفوظ من الاستماع فقط، وتبقى التنزيلات. يُعاد تحميله عند الاستماع مرة أخرى.`, `مسح`/`إلغاء`. Empty: `لا توجد تنزيلات بعد.` Groups per reciter (collapsible, `عرض السور`/`إخفاء السور`): name (or `القارئ {id}`), line `اكتمل تنزيل {surahsLabel(n)}` when all done, else `اكتمل {done} من {surahsLabel(n)}`, then ` • {size}`; delete-all icon → dialog `حذف التنزيلات` / `تُحذف كل السور المنزّلة بصوت {name or "هذا القارئ"} من الجهاز.` / `حذف`/`إلغاء`. Rows `سورة {name}` + status text:
`DONE → منزّلة • {size}`, `DOWNLOADING → جارٍ التنزيل {pct}٪` (or `جارٍ التنزيل`) + linear progress, `QUEUED → في الانتظار`, `RESTARTING → يُعاد التنزيل`, `STOPPED → متوقفة`, `REMOVING → تُحذف`, `FAILED → تعذّر التنزيل` (error colour, retry button `إعادة التنزيل`). Delete icon `حذف السورة`.

`surahsLabel(n)`: 1 `سورة واحدة`, 2 `سورتين`, 3–10 `{n} سور`, else `{n} سورة`.
`formatByteSize`: KiB/MiB/GiB base 1024; `≥GiB` one decimal (drop `.0`) unit `غيغابايت`; `≥MiB` rounded integer `ميغابايت`; else rounded KiB (min 1 if >0) `كيلوبايت`; Arabic digits and `٫`. Examples `٣٤٠ ميغابايت`, `١٫٢ غيغابايت`.

### A6. Playback model

Two playlist shapes, both live in a single app-wide `RecitationController` (`@MainActor @Observable`, owned by the app, not a view — iOS has no separate service process, so the "reconnect/adopt" logic of Android `onForeground/adoptPlayerState` collapses to just observing the singleton).

**Continuous** (`playFrom(ref)`): playlist = whole surah files `ref.surah … 114`; start at index 0, position `timing.startOf(ref.ayah)` (ayah 1 → 0 so isti'adha/basmala are heard); repeat off. iOS: `AVQueuePlayer` with the current + next surah item only (enqueue the following one on `AVPlayerItemDidPlayToEndTime`/when item changes) — don't build 114 items up front.

**Clip plan** (`playPlan(plan)`, also `listenTo(ref) = playPlan(.single(ref))`): each ayah is its own clip of the surah file with exact start/end. iOS: `AVPlayerItem` per clip, `seek(to: start, toleranceBefore:.zero, toleranceAfter:.zero)` before play and `forwardPlaybackEndTime = end`. Keep a lazy window of ~3 items in the `AVQueuePlayer` driven by an index into the planned clip array (plans can be 4000 clips). Endless plan → when the last clip ends, restart at index 0 (Android `REPEAT_MODE_ALL`).

Common start sequence (both): `startCount += 1`, `error = nil`, `active = true`, `buffering = true`, `current = ref`, `clip = nil`, cancel previous start task → `ensureReciter()` (nil → stop buffering) → `mayStream` → `timingFor(reciter, surah)` (error → `NETWORK_ERROR`) → set items, apply `speed`, play.
Plan-only extras: if `ayahTimes > 1 || rangeTimes != 1` save `repeatDefaults = (ayahTimes, rangeTimes)` to storage; `clipCount > 4000` → `TOO_LONG_ERROR`; empty clip list → `PLAYBACK_ERROR`.

**Observable state** (drives bar + page): `active`, `isPlaying`, `buffering`, `current: AyahRef?`, `clip: AyahClip?` (nil in continuous), `error: String?`, `speed` (default 1.0), `repeatDefaults` (default `(7,1)`), `startCount`, `reciters`, `reciter`, `reciterNames`, `listLoading`, `mobileDataPrompt`.

**Position → ayah** (`updatePosition`, every `TICK_MS = 200` ms while foreground & playing; iOS: `addPeriodicTimeObserver(forInterval: 0.2s)` — can run always, it's cheap): clip mode → `current = clip.ref`; continuous → `AyahRef(surah, timing.ayahAt(currentTime) ?? 1)`; if timing not loaded yet → load it in background and set `current = (surah,1)` if surah changed.

**Controls**:
- `togglePlay`: no player/items/error → `playFrom(current)`; playing → pause; ended → seek to item 0 at 0 and play; else play.
- `next`/`previous` priority:
  1. *Single-ayah plan* (`fromAyah == toAyah`): play neighbouring ayah (`AyahSteps`, crosses surahs) as a new single plan (keeps the plan's ayahTimes/rangeTimes via `copy`); at mushaf ends do nothing.
  2. *Clip plan*: jump to `RepeatPlanner.nextAyahStart / previousAyahStart` (skip remaining repetitions of this ayah); nil → nothing.
  3. *Continuous*: target = `AyahSteps.next/previous(current)`; same surah & timing known → seek within item, set `current`; forward into next surah ayah 1 and next item exists → advance to next item at 0; otherwise `playFrom(target)`.
- `changeSpeed(v)`: `player.rate`/`defaultRate = v` (iOS 16+ `defaultRate`) and set `audioTimePitchAlgorithm = .spectral` (or `.timeDomain`) on every item so pitch is kept; persist.
- `selectReciter(r)`: no-op if same; persist id; if active: clip plan → `playPlan(plan.copy(fromAyah: clamp(current.ayah, from…to)))`; else `playFrom(current)`.
- `close()`: stop, clear items, reset all state (active false), dismiss Now Playing.
- Errors from the player item (`AVPlayerItem.status == .failed`, `AVPlayerItemFailedToPlayToEndTime`): `MobileDataBlockedError` in chain or `blocksStreaming` → `WIFI_ONLY_ERROR`; `NSURLErrorDomain` network codes → `NETWORK_ERROR`; else `PLAYBACK_ERROR`. Set `buffering=false`, `isPlaying=false`. Buffering ↔ `timeControlStatus == .waitingToPlayAtSpecifiedRate`.

Error strings (exact):
```
NETWORK_ERROR   = "تعذّر تحميل التلاوة. تحقّق من الاتصال بالإنترنت."
LIST_ERROR      = "تعذّر تحميل قائمة القرّاء. تحقّق من الاتصال بالإنترنت."
PLAYBACK_ERROR  = "تعذّر تشغيل التلاوة."
SERVICE_ERROR   = "تعذّر تشغيل خدمة التلاوة."      (Android-only; unused on iOS)
WIFI_ONLY_ERROR = "التلاوة عبر بيانات الجوال متوقفة. نزّل السورة عبر الشبكة اللاسلكية أو غيّر ذلك من الإعدادات."
TOO_LONG_ERROR  = "المقطع طويل على هذا العدد من التكرار. قلّل الآيات أو مرات التكرار."
```

### A7. Repeat plan (memorisation) — exact semantics

```swift
struct RepeatPlan { surah, fromAyah, toAyah, ayahTimes, rangeTimes }   // ENDLESS = 0
static func single(_ r) = RepeatPlan(r.surah, r.ayah, r.ayah, 1, 1)
struct AyahClip { reciterId, surah, ayah, startMs, endMs, ayahPass, ayahTimes, rangePass, rangeTimes }
```
- `MAX_CLIPS = 4000`. `clipCount = max(0, to-from+1) * ayahTimes * (endless ? 1 : rangeTimes)`.
- `clips(plan, timing, reciterId)`: preconditions `plan.surah == timing.surah`, `1 <= from <= to`, `ayahTimes >= 1`, `rangeTimes >= 0`, `clipCount <= 4000`. Order: `for rangePass in 1...passes { for ayah in from...to { (skip if missing or end<=start) for ayahPass in 1...ayahTimes { clip } } }` with `passes = endless ? 1 : rangeTimes`. **Every ayah including ayah 1 is cut at its own timing** (the opening is NOT repeated). Example: Fatiha 1–7 ×7 ×1 → 49 clips, first starts 6420 ms.
- `nextAyahStart(clips, i)`: first `j > i` with `ayahPass == 1` and (`ayah != here.ayah || rangePass != here.rangePass`), else nil.
- `previousAyahStart(clips, i)`: walk back to the first clip of the current (ayah, rangePass) group; if that is index 0 → 0; else return the first index of the preceding group.
- Media id (Android round-trip only, optional on iOS): `"clip:{reciterId}:{surah}:{ayah}:{ayahPass}:{ayahTimes}:{rangePass}:{rangeTimes}"`; continuous items `"{reciterId}:{surah}"`.

**Repeat sheet** (`RepeatSheet`), opened from bar's repeat chip (from `current`) or ayah card:
- Title `التكرار والحفظ`; subtitle `سورة {name}، من الآية {from}`.
- `إلى الآية`: −/+ stepper (`آية أقل`/`آية أكثر`), clamped `from…ayahCount`; chips `هذه الآية`, `نهاية الصفحة` (last ayah of this surah on from's page, only if > from), `نهاية السورة` (only if count > from).
- `تكرار كل آية`: chips `1,2,3,5,7,10,20`.
- `تكرار المقطع كله`: chips `1,2,3,5,10,∞(بلا توقف)`.
- `timesLabel(n)`: 1 `مرة`, 2 `مرتان` (in chips; `مرتين` in summary), 3–10 `{n} مرات`, else `{n} مرة`.
- Summary: `تُتلى {ayahsLabel(k)}{each}{whole}.` where each = `""` if 1 else `، كل آية {timesLabel}`, whole = ENDLESS `، ويُعاد المقطع حتى تُوقفه`, 1 `""`, else `، ويُتلى المقطع كله {timesLabel}`. `ayahsLabel`: 1 `آية واحدة`, 2 `آيتان`, 3–10 `{n} آيات`, else `{n} آية`. If too long → show TOO_LONG_ERROR in red and disable.
- Button `ابدأ` → `playPlan(RepeatPlan(surah, from, to, each, whole))`.
- Opens with `repeatDefaults` (default 7 × 1).

**Ayah card listen split-button menu**: `من هذه الآية فما بعدها` → `playFrom`; `الآية وحدها` → `listenTo`; `التكرار والحفظ` → repeat sheet. Header "listen" button → `playFrom(first ayah of current page)`.

### A8. Highlight sync and page auto-turn

- Highlight: draw the marker rects of `current` over the page: colour `StatusBlue #2F6FE4` at alpha **0.16**, corner radius 8 (page-image px × baseScale). Separate from selection (green) and bookmarks.
- Auto-turn (`ReaderScreen` l.130): when `current` changes (or ayah data loads, or setting toggles) and `followPage` is on: page = `markerFor(current).page`; if pager is not on it and **user is not mid-swipe**, animate to that page. Setting `قلب الصفحة مع التلاوة` (default **true**, key `recitation_follow_page`), hint `أوقفه لتتصفح صفحات أخرى والتلاوة مستمرة؛ تبقى الآية مظلّلة في صفحتها.`

### A9. Background playback, Now Playing, remote commands

Android: `MediaSessionService` + ExoPlayer (`USAGE_MEDIA`, `CONTENT_TYPE_SPEECH`, handles audio focus, pauses on becoming-noisy, wake lock network); notification channel `التلاوة`; swiping the app away keeps playing if playing.

iOS mapping:
| Android | iOS |
|---|---|
| MediaSessionService foreground | `UIBackgroundModes: audio` in Info.plist; `AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)`; `setActive(true)` on play |
| audio focus (call pauses) | `AVAudioSession.interruptionNotification`: `.began` → state paused; `.ended` with `.shouldResume` → resume |
| becoming noisy | `routeChangeNotification` reason `.oldDeviceUnavailable` → pause |
| media notification / lock screen | `MPNowPlayingInfoCenter.default().nowPlayingInfo` |
| media buttons | `MPRemoteCommandCenter`: `play`, `pause`, `togglePlayPause`, `nextTrackCommand` → `next()` (next ayah), `previousTrackCommand` → `previous()`; disable `skipForward/Backward`, `changePlaybackPosition` optional (enable within item) |
| `setSessionActivity` (tap opens app) | automatic |

Now Playing fields: continuous `MPMediaItemPropertyTitle = "سورة {name}"`, clip `"سورة {name} • الآية {n}"`; `Artist = reciter.name`; `AlbumTitle = "نتلو"`; `AlbumTrackNumber = surah` (continuous); `PlaybackDuration`, `ElapsedPlaybackTime`, `PlaybackRate = speed` (0 when paused); artwork = app icon. Update on item change, play/pause, rate change and seeks.

### A10. Recitation bar (floating edge drawer) — UI states

Shown only while `active`. A drawer docked to the **physical right** edge, floating over the page (page never resizes).

- **Folded handle**: 30×40 pt, corner radius 16 on the left (inner) corners only, fill = theme primary, content onPrimary, shadow 4, opacity = `handleOpacity/100` clamped 0.25…1 (setting `وضوح زر التلاوة المطويّ`, 25–100, default **85**, key `recitation_handle_opacity`; hint `ينطوي شريط التلاوة بعد ثوانٍ إلى زر صغير على حافة الشاشة؛ «معتم» يُبقيه ظاهراً تماماً.`). Vertical position `handlePos` 0 (top)…1 (bottom), default **0.62**, draggable vertically on handle (travel = height − 40), saved on drag end (`recitation_handle_pos`). Tap → open. A11y `فتح شريط التلاوة`. Fade in 220 ms (delay 120), out 100 ms.
- **Open panel**: width `min(screenWidth − 8, 440)`, centred vertically on the handle and clamped to the screen; corner 18 on left corners; surface colour; shadow 6; slides in from the right 260 ms + fade 200; out 220 ms. The handle sits at the right end of the panel (tap → fold, a11y `طيّ شريط التلاوة`, also draggable).
- **Auto open/fold**: opens when `startCount` changes and whenever `error != nil`; folds after **5 s** (`AUTO_COLLAPSE_MS = 5000`) untouched; any control touch restarts the timer; never auto-folds while an error is shown (an error forces open).
- **Handle icon**: error → error-outline in error colour; buffering → 16 pt spinner; playing → "graphic EQ" glyph pulsing alpha 0.55↔1 every 900 ms (SF Symbol `waveform`); idle → headphones (`headphones`). Folded: onPrimary tint; open: primary tint.
- **Line 1**: error → error text (bold, error colour, max 2 lines) ; else `{surahName}` in primary + ` • آية {n}` (bold label), then reciter chip in blue `#2F6FE4` (icon person-voice, name or `اختيار القارئ`, dropdown arrow, a11y `تغيير القارئ`) → reciter picker. Then close ✕ 22 pt in red `#E53935` (a11y `إغلاق التلاوة`), 36 pt target.
- **Line 2**: speed chip (filled; icon speedometer, text `formatSpeed`, primary+bold when ≠ 1) → menu of `0.5, 0.75, 1, 1.25, 1.5, 1.75, 2` with `(عادية)` after 1 and a check on current; repeat chip (filled; `repeat` icon, a11y `التكرار والحفظ`; text `تكرار` or the repeat label in primary bold) → repeat sheet; spacer; previous ayah (chevron pointing right in RTL, a11y `الآية السابقة`, 42 pt/28 icon); play button 38 pt filled (buffering & no error → spinner; error → refresh `إعادة المحاولة`; playing → pause `إيقاف مؤقت`; else play `تشغيل`); next ayah (`الآية التالية`).
- `formatSpeed`: hundredths → `"{whole}"` or `"{whole}.{frac}"` (one digit if frac%10==0) in Arabic digits + `×`, e.g. `١×`, `١٫٢٥×`, `٠٫٥×`.
- **Repeat label** (from `clip`): `ayahTimes > 1` → `"{ayahPass} من {ayahTimes}"`; else `rangeTimes > 1` → `"{rangePass} من {rangeTimes}"`; else `rangeTimes == 0` → `"∞"`; else nil.
- Chips: corner 10, min height 34, padding 10×5, spacing 5; filled ground = surfaceVariant @ 0.7.

**Reciter picker sheet**: title `اختيار القارئ`, subtitle `القرّاء الذين تتوفر لتلاواتهم مواضع الآيات، فتتبع الصفحة التلاوة آيةً آية.`, search `ابحث باسم القارئ` (normalized Arabic contains); loading spinner; empty → error or `لا توجد قائمة قرّاء بعد.` + `إعادة المحاولة`; rows name (bold if selected) + rewaya; check `القارئ المختار`. Settings panel 1: title = reciter name or `لم يُختر قارئ بعد`, subtitle rewaya or `القارئ`, button `تغيير القارئ`. Panel 2 `التشغيل` holds follow-page + handle opacity.

### A11. Persisted settings (device-local, `UserDefaults`)

| Key | Type | Default |
|---|---|---|
| `recitation_reciter_id` | Int? | nil → 123 |
| `recitation_speed` | Float | 1.0 |
| `recitation_ayah_times`, `recitation_range_times` | Int | 7, 1 (range missing → 1) |
| `recitation_follow_page` | Bool | true |
| `recitation_handle_pos` | Float | 0.62 |
| `recitation_handle_opacity` | Int 25…100 | 85 |
| `recitation.mobile_data` | String ask/allow/wifi | ask |

---

## Part B — Sharing

Entry points: ayah card `مشاركة` (session kind = Ayah), header/More `مشاركة الصفحة` (kind = Page, ayah nil). Ayah card also has copy: `{textUthmani}\n﴿{surahName} • آية {n}﴾` (toast `تم نسخ الآية`).

### B1. Share session & sheet

`ShareSession(page, ayah?, readingPaletteId)` lives in the reader (survives the range picker): `kind ∈ {Ayah, Span, Page}`, `paletteId` (initially reading theme), `framed = true`, `withHeader = true`, `run: [AyahMarker]?`, `picking`, `format ∈ {Image "صورة", Audio "صوت", Video "فيديو"}`, `withOpening = true`, `highlight = true`.

- `scope()`: Ayah → `.ayahs([ayah])`; Span with run → `.ayahs(run)`; else `.page(page)`.
- `audioAyahs`: Ayah → `[ayah]`; Span → run; Page → page's ayahs of one surah (long-pressed ayah's surah, else first on page).

Sheet (`ShareImageSheet`) layout: title `مشاركة`; subtitle: audio/video → `سورة {spanLabel(audioAyahs)}`, ayahs → `سورة {spanLabel}`, page → `صفحة {n}`. Segmented tabs صورة/صوت/فيديو (only if page has ayahs). Preview (300 pt box, image ≤ 280 tall, corner 12 / 4, a11y `معاينة الصورة`; spinner while rendering; `تعذّر تجهيز الصورة` on failure; keep the previous image during re-render). Video with multiple pages: note `في الفيديو تظهر كل صفحة وحدها حين تصل التلاوة إليها، وهذه أولاها.` Audio clip card (audio & video tabs). Label `ما في الصورة` / `ما في المقطع`; chips `الآية` (if ayah), `عدة آيات` (opens picker), `الصفحة كاملة` / (audio/video) `آيات الصفحة`; in Span: `تعديل الآيات`. `المظهر`: 6 palette chips with a paper/ink swatch. Image+ayahs: switch `ترويسة السورة` — `إطار اسم السورة كما في المصحف، فوق الآيات.` Image: switch `الإطار والمرجع` — `اسم السورة، ورقم الآية والصفحة، واسم التطبيق.` Video with >1 ayah: switch `تظليل الآية الجارية` — `تتظلّل كل آية في الفيديو وهي تُتلى.` Then audio options. Pinned buttons: `مشاركة` (+ ` • {size}` for audio), save (gallery/music/movies), `نص` (image tab, ayahs only).

`spanLabel`: one ayah `{surah} • الآية {n}`, else `{surah} • الآيات {a}–{z}` (en dash U+2013).

File names: ayahs `natlu-{surah}-{ayah}` or `natlu-{surah}-{a}-{z}`; page `natlu-page-{page}`; `.png`.

### B2. Share as text

```
body = ayahs.count == 1 ? textUthmani
     : ayahs.map { "\($0.textUthmani) ﴿\(arabic($0.ayahNumber))﴾" }.joined(" ")
text = body + "\n" + reference
reference = ayahs ? "﴿" + spanLabel(ayahs) + "﴾"
                  : "﴿صفحة {n} • {surahs joined '، '}﴾" (or "﴿صفحة {n}﴾")
```
Nil (button hidden) if any ayah's text is blank. Sent alone (no app link). Image share caption = `withAppLink(reference)`.

`withAppLink(caption) = caption + "\n\nتطبيق نتلو: " + STORE_LINK`. Android link `https://play.google.com/store/apps/details?id=com.mushaf.reader`; iOS: use the App Store URL (constant, TBD by publishing).

Audio/video caption (`caption`): `﴿{spanLabel}﴾` + `\nبصوت {reciter}` (+ ` — {rewaya}` if non-blank) + `\nالتلاوة من mp3quran.net`, then `withAppLink`.

iOS: `ShareLink(item: url, message: Text(caption))` or `UIActivityViewController(activityItems: [fileURL, caption])` (the latter is better: WhatsApp takes text + file). For image prefer `[UIImage or file URL, caption]`. Save: image → `PHPhotoLibrary.shared().performChanges { PHAssetCreationRequest… }` with `NSPhotoLibraryAddUsageDescription` (Android saves to `Pictures/Natlu`; optionally create album "Natlu"); video → Photos as video; audio → no music library on iOS: offer `UIDocumentPickerViewController(forExporting:)` (Files) — toast strings: `حُفظت الصورة في معرض الصور` / `تعذّر حفظ الصورة`, `حُفظ المقطع في مجلد الموسيقى` (iOS: say `حُفظ المقطع في الملفات`) / `تعذّر حفظ المقطع`, `حُفظ الفيديو في مجلد الأفلام` (iOS: `حُفظ الفيديو في معرض الصور`) / `تعذّر حفظ الفيديو`, `تعذّر تجهيز الصورة`, `تعذّر مشاركة المقطع`.

Temp share files: `Caches/shared/` — files older than 1 h deleted whenever a new one is made (`KEEP_MS = 3600000`). iOS: `FileManager.default.temporaryDirectory/shared`.

### B3. Range picker (`AyahRangePicker`, multi-ayah)

Full-screen pager of mushaf pages, title `اختر الآيات`, subtitle `spanLabel(current span)`, `تم` button; hint `اسحب أحد الطرفين، أو اضغط آية ليمتد التحديد إليها — ولو في صفحة أخرى.`; bottom bar ‹ `صفحة {n}` › (a11y `الصفحة السابقة`/`الصفحة التالية`). Indices over all ayahs of the mushaf in reading order. Rules (`SpanRules`, `AyahSpan` — port with tests): same surah only, `MAX_SPAN_PAGES = 3`; drag moves one end (crossing the anchor hands the finger to the other end); tap before span extends start, after/inside sets end; tap in another surah starts a new single span; tap that would exceed 3 pages is refused with toast `يمتد التحديد إلى ثلاث صفحات على الأكثر`.

### B4. Share image renderer

Always cut from the printed page asset `pages/{p}.webp` (1106×1789 px) — never retyped text.

**Scope**: `.page(p)` (whole page image) or `.ayahs([AyahMarker])` (one surah, ≤3 pages).

**Cut for ayahs, per page** (`excerpt`):
1. Page marker rects (`AyahMarker.rects` x,y,w,h in page px), all ayahs of the page → `InkRect(owner = index in page markers)`. Chosen = rects of the kept verse keys.
2. `top = max(0, minY(chosen) − CUT_MARGIN 26)`, `bottom = min(h, maxBottom + 26)`.
3. Read window `[top − LOOK_AROUND 118, bottom + 118]` clamped.
4. Ink = `min(r,g,b) < INK_BELOW 246`.
5. `InkOwnership.keepMask` → non-kept pixels set to white.
6. If single page and all chosen rects on one line (one distinct y): crop horizontally to `[minX − SIDE_PAD 24, maxX + 24]`; else full width.
7. Multiple pages: stack pieces vertically on white, no rule between; record per-page shift `(−left, yOffset − top)` for highlight.

**InkOwnership** (pure; port with its tests): 8-connected component labelling (two-pass union-find); for each blob count pixels inside each owner's rects (per-row rect lists); owner = max hits; if no hits → nearest rect vertically among rects spanning the blob's centroid x, within `MAX_GAP = 28` px, else no owner (headers, ornaments). Keep blob iff owner ∈ keep set. Line pitch on the page: 118 px, band 101.5 px.

**Recolor** (same as reader page): light palettes → multiply by `paper` (skip if white); dark palettes → colour matrix `pageTint(paper, ink, lo=0.12)`: `k = 1/(1−lo)`, per channel `d = k*(p−i)`, row `[d*.299, d*.587, d*.114, 0, 255*(i − lo*d)]`. iOS: Core Image `CIColorMatrix` (or `CIMultiplyCompositing` for light), or vImage.

Palettes (`id, label, paper, ink, dark`):
`light فاتح #FFFFFF #20251F` · `sepia ورقي #F2E4C9 #3A2C18` · `mint أخضر هادئ #E4EEE2 #1E2E22` · `dark ليلي #000000 #FFFFFF dark` · `brown بنّي داكن #241A10 #E9DCC4 dark` · `navy أزرق داكن #101B2B #D8E4F2 dark`.
Accent: light `#276F54`, dark `#79C5A0`.

**Highlight** (video): ayah rects + shift, round rect corner 12 px, accent at alpha 0.18 (light) / 0.28 (dark), drawn on recolored text.

**Surah header** (`SurahHeaders`): surah 1, 2 → bundled `surah_headers/{1,2}.webp` (1089×124); surahs 3–114 → crop band `(left, top, right, bottom)` from `pages/{page}.webp` per table `BOXES` in `A/java/com/mushaf/reader/share/SurahHeaders.kt` (copy verbatim; e.g. surah 3 = page 50, top 6, bottom 130, left 8, right 1097). Recolored like the text. Cache the last decoded header. Used only for `.ayahs` with `withHeader`.

**Plain (unframed) card**: pad = round(pageWidth × 0.045); width = max(text.w, header.w) + 2·pad; height = (header.h + HEADER_GAP 18 if header) + text.h + 2·pad; paper fill; header centred at top pad; text centred below.

**Framed card** (units `u = pageWidth / (1080 − 2·(26+52)) = pageWidth/924`; card width = 1080·u so text is 1:1 with page px):
- `inset 26u`, `padX 52u`, `padTop = (title ? 44 : 34)u`, title block = header.h + 18 (header) | 70u+26u (typed title) | 0; foot block `26u+22u+50u`; padBottom `34u`; height = 2·inset + padTop + titleBlock + text.h + footBlock + padBottom.
- Paper fill. Outer frame rect inset 26u, corner 6u, stroke 2u accent@0.55; inner frame 7u inside, corner 3u, stroke 1u ink@0.18.
- Title (only `.ayahs` without header): `سورة {name}` in **Noto Naskh Arabic Bold** 44u accent, centred, baseline y+50u; side rules stroke 2u accent@0.4, length 120u, gap 22u from text, at baseline−14u.
- Text bitmap centred; then `y += text.h + 26u`; divider from left to right edge (inset+padX), stroke 1.5u ink@0.18; `y += 22u`; baseline `y + 36u`.
- Footer RTL: reference right-aligned at right edge in **IBM Plex Sans Arabic SemiBold** 30u ink; detail right of it after a 14u gap in **IBM Plex Sans Arabic Medium** 25u muted (`muted = lerp(paper, ink, 0.62)`); app icon (round launcher) 46u at left, centred on `y+25u`; app name `نتلو` in Plex SemiBold 28u muted, left-aligned at `left + 46u + 12u`.
- Labels: ayahs → reference `{surah} {a}` or `{surah} {a}–{z}`, detail `الجزء {j or j1–j2} • صفحة {p or p1–p2}`; page → `صفحة {p}`, detail `{surahs joined "، "} • الجزء {j}` (parts omitted if blank).
- Fonts to bundle: `noto_naskh_arabic_bold.ttf`, `ibm_plex_sans_arabic_{medium,semibold}.ttf` (`A/res/font/`).
- Cache the last cut keyed by page or verse-key list (theme/frame changes re-use it). Preview copy scaled to fit 2048 px longest side.

iOS: do this in Core Graphics (`CGContext`/`UIGraphicsImageRenderer` with `scale = 1`, explicit pixel sizes) on a background task — **not** SwiftUI `ImageRenderer` (pixel-exact layout from page assets, multi-thousand-px tall images). WebP decode: `UIImage(contentsOfFile:)` supports WebP on iOS 14+; for region decode of headers use `CGImageSource` + `cropping(to:)`. Share PNG (`pngData()`).

### B5. Audio clip export

- `AudioClips.range(timing, from, to, withOpening)`: start = `from==1 && withOpening ? 0 : start(from)`; end = `end(to)`; nil if either ayah missing or duration ≤ 0.
- `hasOpening` = ayah 1 start ≥ `MIN_OPENING_MS 1500`. Offer opening switch only when first ayah is 1 and hasOpening: label `مع الاستعاذة` for surah 1 and 9, else `مع الاستعاذة والبسملة`; hint `ما يقرؤه القارئ قبل الآية الأولى.`
- `MAX_DURATION_MS = 20 min` → `المقطع أطول من عشرين دقيقة. اختر آيات أقل.`; missing timing → `لا يتوفر توقيت هذه الآيات عند هذا القارئ.`
- Export: AAC 128 kbps in MP4 (`.m4a`, mime `audio/mp4`), fade-in 120 ms, fade-out 300 ms (`gain = min(clamp(t/in), clamp((dur−t)/out))`), reads through the same cache/mobile-data guard. File name `clipName = spanLabel without " • الآيات"/" • الآية" + " - " + reciter.name`, chars `\/:*?"<>|` → space, trimmed (e.g. `البقرة ٢٥٥–٢٥٧ - مشاري العفاسي.m4a`).
- Re-made automatically when reciter, first/last ayah, opening choice, or retry counter change.
- Status card: waiting `جارٍ تحميل القرّاء…`; preparing `جارٍ تجهيز المقطع {pct}٪` or `…`; failed message + `إعادة المحاولة`; ready → mini player (play/pause `استماع إلى المقطع`/`إيقاف مؤقت`, slider, `m:ss` clocks in Arabic digits; at end pauses & rewinds; playing it pauses the recitation via audio session). Reciter row `القارئ` + `تغيير` (opens reciter picker; choice also becomes reader's reciter). Share button `مشاركة • {size}` with size `"{x.x} م.ب"` (<10 MB one decimal, else integer).
- Failure messages: mobile-data blocked → `أنت على بيانات الجوال، والتلاوة لا تُجلب عليها إلا إن سمحت بذلك في إعدادات التلاوة. السور المحمّلة تعمل بلا إنترنت.`; IO → `تعذّر جلب التلاوة. تحقّق من الاتصال، أو حمّل السورة لتعمل بلا إنترنت.`; else `تعذّر تجهيز المقطع.` (video replaces `المقطع` with `الفيديو`).

iOS pipeline: source asset = local download file if present, else the cache-backed `AVURLAsset` (custom scheme). `AVMutableComposition` with the audio track inserted for `CMTimeRange(start,end)`; `AVMutableAudioMix` with `AVMutableAudioMixInputParameters.setVolumeRamp(fromStartVolume:0, toEndVolume:1, timeRange: 0…0.12s)` and `(1→0)` over the last 0.3 s; export with `AVAssetExportSession(presetName: AVAssetExportPresetAppleM4A)`, `outputFileType = .m4a`. For an exact 128 kbps use `AVAssetReader` + `AVAssetWriter` (`AVFormatIDKey: kAudioFormatMPEG4AAC, AVEncoderBitRateKey: 128_000`) instead — preferred, since MP3Quran bitrates vary up to 320 kbps. Progress: poll `exportSession.progress` every 250 ms; cancellation deletes the partial file. If streaming the source is slow/unsupported for `AVAssetReader`, first fetch the byte range for `[start,end]` (CBR: `offset ≈ start_ms × bitrate/8`) into a temp MP3 via the cache, then cut locally.

### B6. Video export

- Frame: 1080×1920 (9:16), paper colour fill, card scaled to fit inside a 48 px margin, centred, never cropped (`VideoFrame`). Card is always **framed** and **with header**, palette from the session.
- `VideoPlan.segments(ayahs, timing, range, highlight)` (pure, port tests): one picture per ayah; segment i runs from its start (first = `range.start`) to next ayah's start (last → `range.end`); starts clamped into range and made non-decreasing; each segment's picture = the page of that ayah with that ayah lit (`highlight` only if switch on **and** >1 ayah); no highlight → one picture per page. Merge neighbours with the same (page, highlight); fold segments < `MIN_SEGMENT_MS 600` into the previous (first into the next); durations sum exactly to the clip.
- Each still rendered via B4 with `scope = ayahs on that page`, saved PNG `Caches/video/frame-{i}.png` (dir cleared first). Progress label `جارٍ رسم الصور {i} من {n}` then `جارٍ صنع الفيديو…` / `جارٍ صنع الفيديو {pct}٪`.
- Encode: H.264, 2 fps, ~1 Mbps, key frame every 10 s; the m4a from B5 is **passed through** (not re-encoded); MP4 with index at the end (non-streamable, smaller). Output `{clipName}.mp4`, mime `video/mp4`. Made on demand (share/save tap), cached while key `(verseKeys, paletteId, lit, audio path, audio mtime)` is unchanged.

iOS: `AVAssetWriter(outputURL:, fileType: .mp4)`, video input `AVVideoCodecType.h264`, 1080×1920, `AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_000_000, AVVideoMaxKeyFrameIntervalKey: 20, AVVideoMaxKeyFrameIntervalDurationKey: 10]`, `AVAssetWriterInputPixelBufferAdaptor`; append each still's pixel buffer at its start time and repeat at 2 fps (or append once per segment plus a final frame at the end time — still images only need presentation times); audio input with `outputSettings: nil` (passthrough) fed by `AVAssetReaderTrackOutput(outputSettings: nil)` from the m4a. `shouldOptimizeForNetworkUse = false`. Alternative: `AVMutableComposition` + `AVVideoCompositionCoreAnimationTool` — not recommended (heavier).

### B7. Android → iOS API map (summary)

| Android | iOS |
|---|---|
| ExoPlayer + MediaSessionService | `AVQueuePlayer` in an app-level `@Observable` controller; `AVAudioSession(.playback,.spokenAudio)`; `UIBackgroundModes=audio` |
| MediaItem ClippingConfiguration | `AVPlayerItem` + exact `seek` + `forwardPlaybackEndTime` |
| REPEAT_MODE_ALL | re-enqueue from clip index 0 |
| setPlaybackSpeed (pitch kept) | `rate`/`defaultRate` + `audioTimePitchAlgorithm = .spectral` |
| Player.Listener / ticker 200 ms | KVO `timeControlStatus`, `currentItem`; `addPeriodicTimeObserver(0.2s)` |
| Media notification, lock screen | `MPNowPlayingInfoCenter`, `MPRemoteCommandCenter` |
| Audio focus / becoming noisy | interruption & route-change notifications |
| SimpleCache + CacheDataSource | `AVAssetResourceLoaderDelegate` + sparse range cache + `URLSession` Range requests |
| DownloadManager/DownloadService/WorkManager | background `URLSession`, `allowsExpensiveNetworkAccess` |
| ConnectivityManager.isActiveNetworkMetered | `NWPathMonitor` `isExpensive`/`isConstrained` |
| SharedPreferences / DataStore | `UserDefaults` |
| Media3 Transformer audio | `AVAssetReader`/`AVAssetWriter` (AAC 128k) or `AVAssetExportSession` + `AVAudioMix` ramps |
| Transformer image sequence + transmux | `AVAssetWriter` + pixel buffer adaptor + passthrough audio input |
| Bitmap/Canvas renderer | Core Graphics / `UIGraphicsImageRenderer(scale:1)`; Core Image for recolor |
| BitmapRegionDecoder | `CGImageSource` + `CGImage.cropping(to:)` |
| FileProvider + ACTION_SEND chooser | `UIActivityViewController` / `ShareLink` with file URL + caption |
| MediaStore Pictures/Music/Movies `Natlu` | `PHPhotoLibrary` (image, video); Files export (audio) |
| Toast | transient overlay/banner |
| ModalBottomSheet | `.sheet` + `.presentationDetents([.large])` |

### B8. Test parity checklist (XCTest)

Port every case from: `RecitationModelsTest` (JSON parsing incl. the sample above, `ayahAt` boundaries, `startOf(1)==0`, ayah-0 intro, rejecting ayah-less tables, AyahSteps edges, default id not hidden), `RepeatPlanTest` (49 clips for Fatiha ×7, single clip 17640–21280, pass ordering `[2,2,3,3]×3`, endless = one pass, next/previous indices `3, 9, nil, 0, 0, 6`, >4000 refused), `AudioClipsTest`, `AyahSpanTest`, `InkOwnershipTest`, `SurahHeadersTest`, `VideoPlanTest`.
