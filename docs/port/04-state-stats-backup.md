# 04 — Local state, statistics, khatma, backup, cloud sync, updates

Porting spec for the iOS (SwiftUI) version of «نتلو». Source of truth: the Android app at
`/Users/zahmee/Documents/quran_android/mushaf_app` (versionName 0.23.0, versionCode 68).
All paths below are relative to `app/src/main/java/com/mushaf/reader/` unless stated.

> **Correction to the brief:** the app no longer has *two* bookmark slots. Since 0.20.0 it has
> **four** (gold, violet, red, teal). The first two keep their old storage and JSON names
> (`bookmarks`, `bookmarks2`), so a backup from the two-slot era still decodes. See §5.

The two rules for interchange with Android:

1. **The backup file (§7) has to match byte-for-byte in meaning.** That means the same field
   names, the same gzip container, the same validation, and the same defaults for missing fields.
2. **The Firestore layout (§9–§11) has to match exactly.** That covers collection names, field
   names, field *types* (int vs double vs timestamp) and the username→email derivation.
   Otherwise an iPhone and an Android tablet cannot share one account.

---

## 1. Storage overview and iOS equivalents

| Android | What | iOS recommendation |
|---|---|---|
| DataStore `reading` | settings, progress, bookmarks, cloud/update bookkeeping (§2) | `UserDefaults` (standard suite), **same key names**. Sets go in as `[String]`/`[Int]` arrays. Wrap it in one `ReadingStore` type with typed accessors and the defaults below. |
| DataStore `cloud_sync` | sync device state (§2.3) | `UserDefaults(suiteName: "cloud_sync")` or `sync.`-prefixed keys |
| DataStore `cloud_health` | cloud fault bookkeeping (§2.4) | `UserDefaults(suiteName: "cloud_health")` |
| Room `quran_reader.db` v4 | `sessions`, `khatmas`, `notes` (§3) | SwiftData (`@Model`) **with an explicit `id: Int64`** that you assign from a monotonic counter, since backup JSON carries ids. GRDB/SQLite with `AUTOINCREMENT` is equally valid and maps 1:1. |
| WorkManager periodic 1 day | daily cloud backup | `BGAppRefreshTask` / `BGProcessingTask` plus a foreground "due" check (§10.6) |
| WorkManager one-time, CONNECTED | push reading sync | immediate push when `NWPathMonitor` is satisfied; `beginBackgroundTask` on background; retry on next foreground / BG refresh (§11.6) |
| SAF CreateDocument/OpenDocument | backup file | `.fileExporter` / `.fileImporter` (§8) |
| Firebase Auth + Firestore (BoM) | cloud | Firebase iOS SDK via SPM: `FirebaseAuth`, `FirebaseFirestore` only (no Storage, no Analytics, no Crashlytics) |
| Play In-App Updates (flexible) | update nudge | App Store lookup API + "open App Store" (§13) |
| `android.icu.util.IslamicCalendar` UMALQURA | Hijri dates | `Calendar(identifier: .islamicUmmAlQura)` (§6) |

Device-local vs backed-up: anything marked **local** below never travels in a backup and must
not be restored from one.

---

## 2. Persisted preferences (DataStore → UserDefaults)

### 2.1 `reading` store: settings that ARE backed up (`ReadingStore.Settings`)

Defaults are the **fresh-install** defaults (`ReadingStore.settings()`). These differ from the
**backup-decode** defaults for missing JSON fields; those are in §7.4.

| Key | Type | Default | Notes |
|---|---|---|---|
| `last_page` | Int | `1` | continue-reading page |
| `theme_id` | String | `"light"` | palette id; `"dark"` = DARK_THEME_ID |
| `dark_theme` | Bool | — | legacy, read-only: if `theme_id` is absent and this is true, use `"dark"`. iOS: ignore. |
| `fill_screen` | Bool | `true` | narrow-screen value |
| `fill_screen_wide` | Bool | = `fill_screen` | wide screen means width ≥ 600 dp/pt |
| `visited_pages` | StringSet of ints | `[]` | pages opened. **Always read as `visited ∪ read`.** |
| `read_pages` | StringSet of ints | `[]` | pages dwelt on ≥ 20 s. Invariant: read ⊆ visited. |
| `hidden_header_buttons` | StringSet | `["bookmark2"]` | then folded (§5.4) |
| `bar_buttons` | StringSet | `["bookmark","fill","hide"]` | then folded (§5.4) |
| `button_colors` | StringSet `"id=color"` | `[]` | map encoding: split at first `=`; drop an entry if `=` is at index 0 or at the end |
| `big_buttons` | Bool | `true` | |
| `show_clock` | Bool | `false` | |
| `show_session_timer` | Bool | `true` | |
| `show_surah_number` | Bool | `false` | |
| `show_surah_ayah_count` | Bool | `false` | |
| `show_surah_progress` | Bool | `false` | |
| `show_juz_progress_percent` | Bool | `false` | |
| `show_juz_progress_pages` | Bool | `false` | |
| `show_reading_position` | Bool | `false` | |
| `clock_color` | String | `"muted"` | |
| `session_timer_color` | String | `"muted"` | |
| `show_button_page` | Bool | `true` | full-screen restore-header chip |
| `button_page_color` | String | `"red"` | |
| `show_header_button_opacity` | Int % | `100` | clamp 25…100 |
| `button_pos_fraction` | Float | `-1` | 0…1, −1 = never moved |
| `show_bottom_juz_bar` | Bool | `true` | |
| `bottom_juz_bar_color` | String | `"red"` | |
| `bottom_juz_bar_thickness` | Int dp | `4` | |
| `bottom_juz_bar_opacity` | Int % | `100` | |
| `show_top_surah_bar` | Bool | `true` | |
| `top_surah_bar_color` | String | `"green"` | |
| `top_surah_bar_thickness` | Int dp | `4` | |
| `top_surah_bar_opacity` | Int % | `100` | |
| `show_page_side_indicator` | Bool | `true` | |
| `page_side_indicator_color` | String | `"green"` | |
| `page_side_indicator_thickness` | Int dp | `4` | |
| `page_side_indicator_length` | Int dp | `40` | |
| `page_side_indicator_opacity` | Int % | `70` | |
| `khatma_started_at` | Long ms | `0` | 0 = not initialised. On first launch the VM sets it to `now` and persists it. |
| `vertical_paging` | Bool | `false` | |
| `keep_screen_on` | Bool | `true` | iOS: `UIApplication.shared.isIdleTimerDisabled` |
| `edge_margin` | String | `"auto"` | one of `none, auto, small, medium, large` |
| `show_note_marks` | Bool | `true` | |
| `note_mark_opacity` | Int % | `45` | clamp 10…100 |
| `hidden_bookmarks` | StringSet of ints | `[]` | slot indices 1…3 only (never 0); see §5 |

### 2.2 `reading` store: bookmarks (backed up)

| Key | Type | Default |
|---|---|---|
| `bookmarks` / `bookmarks2` / `bookmarks3` / `bookmarks4` | StringSet of verse keys `"S:A"` | `[]` |
| `bookmark_name_1` … `bookmark_name_4` | String | absent (= no name) |

Each slot set holds 0 or 1 key; the app uses `firstOrNull()`. On iOS, store `String?` per slot,
but read and write arrays to stay tolerant.

### 2.3 `reading` store: DEVICE-LOCAL keys (never in a backup)

| Key | Type | Default | Meaning |
|---|---|---|---|
| `defaults_version` | Int | — | DEFAULTS_VERSION = 1. iOS is always a fresh install, so write `1` and use the defaults above. You can skip the pre-v1 migration (which wrote old values for existing installs). |
| `last_backup_at` / `last_backup_name` / `last_backup_size` | Long / String / Long | absent | last *file* export, shown on the backup screen. Ignored if at ≤ 0 or the name is blank. |
| `update_checked_at` | Long | `0` | last update check (§13) |
| `update_dismissed_version` | Int | `0` | version the reader waved away |
| `update_dismissed_at` | Long | `0` | |
| `whats_new_seen` | Int | `0` | WhatsNew.RELEASE last shown (currently 68) |
| `cloud_device_id` | String UUID | created on first use | identifies this install in the cloud |
| `cloud_username` | String | absent | signed-in display name; blank = none |
| `cloud_auto_backup` | Bool | `false` | set `true` on sign-in/up |
| `cloud_last_upload_at` | Long | `0` | |
| `cloud_fingerprint` | String hex | absent | SHA-256 of last uploaded content (§10.4) |
| `recitation_reciter_id`, `recitation_speed`, `recitation_ayah_times`, `recitation_range_times`, `recitation_follow_page` (def true), `recitation_handle_pos`, `recitation_handle_opacity` (def 85, 25…100) | — | — | recitation (other spec) |
| `anaa_in_menu` (def true), `anaa_shortcuts` (def `{tasbih,prayer}` ids) | — | — | other spec |
| `explanation_source`, `pinned_sources`, `explanation_text_scale` (def 100; steps 60,70,85,100,115,130,150,175), legacy `preferred_tafsir`, `preferred_pack` | — | — | other spec |

`setCloudAccount(null)` (sign-out/delete) removes `cloud_username`, `cloud_auto_backup`,
`cloud_last_upload_at` and `cloud_fingerprint`. It keeps `cloud_device_id`.

### 2.4 `cloud_sync` store (device-local)

| Key | Type | Meaning |
|---|---|---|
| `page_at` | Long | local-clock time of the last real page turn |
| `bookmark_at` | Long | local time the gold bookmark last changed (set or cleared) |
| `bookmark_key` | String? | current gold verse key (removed when cleared) |
| `bookmark_page` | Int? | its page |
| `clock_offset` | Long | serverTime − localTime (ms) |
| `last_sync_at` | Long | |
| `outbox` | StringSet | pending marks encoded `"{uuid}|{verseKey}|{page}|{atLocal}"`, at most 100 (oldest dropped) |
| `uploaded_khatmas` | StringSet | khatma ids `k-{completedAt}-{startedAt}` already in the account |
| `dismissed` | String? | the key of the dismissed "elsewhere" offer |

`forgetAccount()` removes `outbox`, `uploaded_khatmas`, `dismissed` and `last_sync_at`. It
keeps the times and the offset.

### 2.5 `cloud_health` store (device-local)

`sync_refused_at` (Long), `sync_refused_message` (String), `backup_refused_at`,
`backup_refused_message`, `backup_last_ok_at`. `recordRefused` keeps the *first* refusal
time. `recordSuccess` removes the refusal and, for BACKUP, sets `backup_last_ok_at = now`.
`clear()` runs on sign-out and on account deletion.

---

## 3. Database (Room v4 → SwiftData/GRDB)

The file is `quran_reader.db`. Migration history: v1 sessions; v2 +khatmas; v3 +sessions.durationMs;
v4 +notes. iOS starts directly at the v4 shape.

```sql
CREATE TABLE sessions (
  id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
  startedAt INTEGER NOT NULL,   -- epoch ms, wall clock
  endedAt   INTEGER NOT NULL,   -- epoch ms
  startPage INTEGER NOT NULL,
  endPage   INTEGER NOT NULL,   -- last page actually read (visited while reading)
  pagesRead INTEGER NOT NULL,   -- DISTINCT pages visited while reading (not the 20 s "read" set)
  durationMs INTEGER NOT NULL DEFAULT 0  -- reading time only, pauses excluded
);
CREATE TABLE khatmas (          -- permanent archive, never cleared from UI
  id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
  completedAt INTEGER NOT NULL, startedAt INTEGER NOT NULL,
  durationDays INTEGER NOT NULL, pagesRead INTEGER NOT NULL
);
CREATE TABLE notes (            -- ayah = 0 means a note on the whole surah
  surah INTEGER NOT NULL, ayah INTEGER NOT NULL, text TEXT NOT NULL,
  createdAt INTEGER NOT NULL, updatedAt INTEGER NOT NULL,
  PRIMARY KEY(surah, ayah)
);
```

Queries used: sessions `ORDER BY startedAt DESC`, last session `ORDER BY id DESC LIMIT 1`,
sums of `durationMs` and `pagesRead`, delete by ids, delete all. Khatmas `ORDER BY completedAt DESC`.
Note limits: `MAX_TEXT = 10_000`; valid place is surah 1…114 and ayah 0…ayahCount(surah).

---

## 4. Reading sessions (`data/stats/ReadingSessionTracker.kt`)

### 4.1 Rules

- **Reading** happens only while the reader is visible and unobscured. In Android terms:
  resumed AND window focused AND no overlay is open. Overlays include stats, khatma map,
  index, search, notes, note editor, about, settings, backup, go-to, selected ayah sheet,
  share, fawaed, and a busy backup operation. On iOS, compute
  `canRead = scenePhase == .active && no sheet/fullScreenCover/overlay presented && !backupBusy`
  and call `setReading(canRead)` on every change.
- Pausing (`setReading(false)`) **does not end the session**. It stops both clocks.
- **The session ends** when the app goes to the background (`MainActivity.onStop` →
  `commitSession()` → `finish()`). It also ends right before a backup or restore
  (`checkpointForBackup`). iOS: `scenePhase == .background`.
- Clocks: durations use a **monotonic** clock (Android `elapsedRealtime`; iOS
  `ProcessInfo.processInfo.systemUptime` or `ContinuousClock`). Dates use the wall clock.
- `startedAt` is the wall time of the first `setReading(true)`. `startPage` is the page at
  that moment.
- Each `setReading(true)` and each page change while reading "visits" the page. That adds it
  to the session's `visitedPages` (a LinkedHashSet), sets `lastReadPage`, and calls `onPageVisited`.
  The callback adds the page to the persistent `visited_pages`.
- **Page read credit:** dwell accumulates per page across pauses. When a checkpoint finds
  `pageDwellMs ≥ 20_000` and the page is not yet credited, `onPageRead(page)` fires once.
  The callback adds the page to `read_pages` **and** `visited_pages`. Changing page checkpoints
  first (crediting the old page if it qualifies), then resets the dwell. A page change while
  paused moves position but earns no credit and no visit until reading resumes.
- `resetPage(p)` (new khatma) accumulates time **without** crediting and resets the dwell,
  so the page you leave cannot be credited to the new khatma.
- `finish()` produces a session only if `accumulatedMs ≥ 1_000`:
  `endedAt = max(lastReadAt, startedAt + accumulatedMs)`, `endPage = lastReadPage`,
  `pagesRead = visitedPages.count`, `durationMs = accumulatedMs`. The tracker then resets,
  keeping the current page.
- `reset(p)` (after a restore or "clear statistics") discards in-memory progress and resumes
  reading if it was reading.
- The header timer shows `durationMs()` live. `sessionStartedAt` = tracker.startedAt or 0.

### 4.2 Related constants

- Read dwell is **20 000 ms**. A session needs at least **1 000 ms** of reading.
- Reading pace (for the wird planner) uses only sessions with `durationMs ≥ 20_000 && pagesRead > 0`.
  If total minutes ≥ 1, pace = `clamp(pages / minutes, 0.2, 4.0)` and `paceFromData = true`.
  Otherwise pace = **0.7** pages/min and `paceFromData = false`.
- Opening the stats screen calls `setReaderVisible(false)` first.
- "Clear all statistics" (`clearAllStats`) deletes all sessions and empties visited/read. It
  **does not** touch the khatma archive or `khatma_started_at`. It resets the tracker.

---

## 5. Bookmarks (four slots)

Implementation: `reader/BookmarkSlots.kt`, `ReaderViewModel.toggleBookmark/setBookmark`.

### 5.1 Slots

| Slot | Storage key | Default name (`BookmarkSlotStyles`) | Title when unnamed |
|---|---|---|---|
| 0 gold (PRIMARY) | `bookmarks` | الذهبية | «العلامة الذهبية» |
| 1 violet | `bookmarks2` | البنفسجية | «العلامة البنفسجية» |
| 2 red | `bookmarks3` | الحمراء | «العلامة الحمراء» |
| 3 teal | `bookmarks4` | الفيروزية | «العلامة الفيروزية» |

- Each slot holds at most one verse key `"surah:ayah"`. Its page comes from the ayah index.
- **Toggle:** choosing slot S on ayah A sets S = A, moving it from wherever it was. Choosing S
  again on the same A clears it.
- **Only slot 0 (gold)** feeds the statistics (`bookmarkPage`/`bookmarkPercent`), the khatma map's
  bookmark cell, and reading sync. Slot 0 can never be hidden.
- Names are cleaned like this: collapse whitespace runs to one space, trim, cut to 20 chars
  (`BOOKMARK_NAME_MAX`), then trim again. A blank name falls back to the colour title.
- Hidden slots are cleaned to `{1,2,3}` only. A hidden slot keeps its place but leaves the
  menus and the page highlight.

### 5.2 Strings

- Place line: `"{surahName} {ayah٫} · ص {page٫}"`, or «غير مستخدمة» when empty.
- Manage row: «إدارة العلامات». Dialog title: «العلامات المرجعية». Buttons: «انتقال», «إزالة», «تم».
- Gold note: «تظهر دائمًا، فالإحصاءات والمزامنة تتبعها». Toggle: «إظهار في القوائم والصفحة».
- Check mark a11y: «على هذه الآية».
- The dialog saves the names and the hidden set together whenever it closes, however it closes.

### 5.3 Sync hook

When slot 0 changes, call `recordBookmark(verseKey?, page?, now)` (§11.2) and enqueue a push.

### 5.4 Retired "bookmark2" header button (apply on every read, including restored backups)

```
secondShown  = "bookmark2" ∉ hidden
foldedHidden = (secondShown ? hidden − "bookmark" : hidden) − "bookmark2"
foldedBar    = ("bookmark2" ∈ bar ? bar + "bookmark" : bar) − "bookmark2"
```

---

## 6. Dates, Hijri, day bucketing

- **Day buckets:** local midnight via `Calendar.current.startOfDay(for:)`. Step days with
  `calendar.date(byAdding: .day, value: n, to:)`, **never** by adding 86 400 000 (DST). Port
  `DayGrid`.
- A session belongs to the day of its `startedAt`.
- **Hijri:** Umm al-Qura (`Calendar(identifier: .islamicUmmAlQura)`). Month names, in order:
  محرم، صفر، ربيع الأول، ربيع الآخر، جمادى الأولى، جمادى الآخرة، رجب، شعبان، رمضان، شوال، ذو القعدة، ذو الحجة.
- **Gregorian month names:** يناير، فبراير، مارس، أبريل، مايو، يونيو، يوليو، أغسطس، سبتمبر، أكتوبر، نوفمبر، ديسمبر.
- All digits are Arabic-Indic (`toArabicDigits`: ASCII 0–9 → U+0660…U+0669).

| Function | Format | Example |
|---|---|---|
| `hijri(ms)` | `"{d} {month} ({m}) {y}هـ"` | «١٩ محرم (١) ١٤٤٨هـ» |
| `hijriMonthYear(ms)` | `"{month} ({m}) {y}هـ"` | «محرم (١) ١٤٤٨هـ» |
| `gregorian(ms)` | `"{d} {month} ({m}) {y}م"` | «٤ يوليو (٧) ٢٠٢٦م» |
| `gregorianMonthYear(ms)` | `"{month} ({m}) {y}"` | «يوليو (٧) ٢٠٢٦» |

The calendar tab's Hijri label uses `firstOfMonthMillis + 14 days`, so it names the Hijri month
covering the middle of the Gregorian month. Other date formats: `yyyy/MM/dd HH:mm` with the `ar`
locale (backup messages and sync), `h:mm a` and `EEEE d` and `MMMM yyyy` with the `ar` locale.

---

## 7. Statistics (`data/stats/StatsRepository.kt`, `reader/Stats*.kt`)

### 7.1 `fullStats(currentPage, totalPages, bookmarkPage)`

All values are computed in memory from all sessions, bucketed by day of `startedAt`.

- `today*`, `yesterdayPages`.
- **Week:** the last 7 days including today (today−6 … today). `weekPages`, `weekDurationMs`,
  `weekActiveDays` (days with ≥ 1 session), `weekAvgPages = weekPages / 7` (integer).
- `monthPages` / `monthDurationMs`: current calendar month. `yearPages`: current year.
  `yearMonthPages[12]`. `monthDays`: one `DayStat` per day of the current month.
- **Streak:** start at today. If today has no session, start at yesterday. Count back while the
  day has ≥ 1 session; any session counts, even one with 0 pages.
- `bestDayPages` = max pages in a day. `longestSessionMs`. `activeDays` = number of distinct
  days with sessions. `totalSessions`, `totalPages` (Σ pagesRead), `totalDurationMs`.
- `khatmaPercent = clamp(bookmarkPage ?? currentPage, 0, total) * 100 / total` (integer).
  `bookmarkPercent` uses the same formula on the gold page.
- `pagesPerMinute`, `paceFromData` (§4.2).

### 7.2 Screen «إحصائيات القراءة» (subtitle «متابعة الورد والختمة والجلسات»)

Tabs: «ملخص», «التقويم», «السجل».

**ملخص** (in order):

1. **Hero «مسار الختمة».** Shows «الصفحة الحالية», «المتبقي» (= total − currentPage, «{n} صفحة»),
   «آخر علامة: صفحة {p} ({pct}٪)», and the button «افتح خريطة الختمة».
2. **«سجل الختمات»** (subtitle «احفظ ختمتك، أو ابدأ من جديد»). Shows «الختمة الحالية»,
   «بدأت {hijri(khatmaStartedAt)}» and «منذ {elapsedLabel}», with the buttons «أتممت الختمة» and
   «بدء ختمة جديدة». Below them: «الختمات المحفوظة ({n})», with rows showing ordinal, hijri,
   gregorian and a duration chip. Empty: «لم تُسجَّل ختمات بعد — أول ختمة تنتظرك.»
   - Elapsed days = `floor((now − startedAt)/86_400_000)`. Label: ≤0 «أقل من يوم», 1 «يوم واحد»,
     2 «يومان», ≤10 «{n} أيام», else «{n} يوماً».
3. **«اليوم»** tile. Metrics «صفحات», «وقت», «جلسات», plus «أمس: {n} صفحة». The comparison line uses
   `diff = todayPages − weekAvgPages`:
   - weekAvg = 0 and today > 0 → «بداية طيبة لهذا الأسبوع»
   - diff > 0 → «أعلى من معدلك الأسبوعي بـ {diff} صفحة»
   - diff = 0 and today > 0 → «على مستوى معدلك الأسبوعي»
   - today = 0 → «لم تسجل قراءة اليوم بعد»
   - otherwise → «تبقى {−diff} صفحة لبلوغ المعدل»
4. **«مقدار القراءة»** (subtitle «الصفحات المقروءة حسب المدة»). Switch «أسبوع/شهر/سنة».
   - Week: average label «متوسط يومي», value total/7.
   - Month: «متوسط يوم القراءة», value total/activeDays(≥1).
   - Year: «متوسط الشهر», value total/activeMonths(≥1). Month abbreviations: ينا فبر مار أبر ماي يون يول أغس سبت أكت نوف ديس.
   - Totals «المجموع» and «الأفضل». Bar height = `value/max*92 + (value>0 ? 8 : 3)` pt.
5. **«ورد مناسب لوقتك»** (subtitle «اختر مدة قصيرة وسيحسب التطبيق الصفحات»). Chips for 5/10/15/30
   («{m} د»), default 10.
   - `pages = max(1, round(pace*min))`, from = currentPage, to = min(from+pages−1, total).
   - Shows «اقرأ {n} صفحة» and «من صفحة {a} إلى صفحة {b}».
   - Pace line: «حسب سرعتك الحالية: {pace}» or «تقدير مبدئي يتحسن مع القراءة».
   - `formatPace`: ≥1 → «{round} صفحة في الدقيقة», else «صفحة كل {round(1/p)} دقيقة».
6. **«إيقاع القراءة»** (subtitle «مقارنة سريعة للفترات الحالية»). Week, month and year pages.
   Streak line: «{n} يوم|أيام متتالية» (يوم only when n = 1), then «أيام نشطة هذا الأسبوع: {n} من ٧».
7. **«الأرقام المهمة»** (subtitle «ملخص طويل المدى»). Rows «أفضل يوم», «أطول جلسة»,
   «أيام القراءة النشطة», and totals «الجلسات», «الصفحات», «الوقت».

`formatDuration`: <1 min «أقل من دقيقة»; «{m} دقيقة»; «{h} ساعة»; «{h} ساعة و {m} دقيقة».
Loading text: «جار التحميل...».

**التقويم:**

- A month grid with **Saturday first**: `firstCol = weekday % 7`, where weekday is 1 = Sunday
  (same on iOS). Day headers: س ح ن ث ر خ ج.
- Navigation a11y labels: «الشهر السابق» and «الشهر التالي». Next is disabled at the current month.
- Cell intensity uses `ratio = pages/monthMax`:
  - 0 → track at 50 %
  - ≤ .33 → primary at .28
  - ≤ .66 → .55
  - ≤ .85 → .80
  - else full primary
  - Use onPrimary text when ratio > .55.
- Legend «أقل … أكثر». Totals «صفحات الشهر», «أيام القراءة», «أفضل يوم». Hint «النقر على يوم يعرض جلساته».
- Day detail: «{n} جلسة • {p} صفحة • {duration}». Rows «الساعة {h:mm a}» and «{duration} • {p} صفحة».
  Empty: «لا جلسات في هذا اليوم.»

**السجل:** sessions grouped year → month («MMMM yyyy», «{p} صفحة • {duration}») → day
(collapsible, a11y «طي الجلسات/توسيع الجلسات»). Empty: «لا توجد جلسات مسجلة بعد» and
«ابدأ القراءة ثم عد إلى هنا لترى سجل الجلسات.»

---

## 8. Khatma cycle and khatma map

### 8.1 Cycle

- `khatma_started_at` anchors the current cycle (it is set to now on first run if 0).
- **«أتممت الختمة»** → confirm dialog «تسجيل ختمة». Body:
  «سيُسجَّل إتمام الختمة بتاريخ اليوم:\n{hijri}\n{gregorian}\n\nثم تبدأ ختمة جديدة تلقائياً من الصفحة ١. سجل الجلسات لا يتأثر.»
  Buttons «حفظ الختمة» / «إلغاء». On confirm:
  - insert a khatma `{completedAt: now, startedAt, durationDays: floor((now−startedAt)/86_400_000), pagesRead: pageCount (always the full 604)}`
  - reload the khatmas and enqueue a sync push
  - reset the cycle with `now` (below).
- **«بدء ختمة جديدة»** → dialog «بدء ختمة جديدة». Body:
  «سيُمسح تقدّمك في الصفحات والأجزاء للختمة الحالية لتبدأ من جديد من الصفحة ١. سجل الختمات المحفوظة وسجل الجلسات لن يتأثرا.»
  Destructive button «بدء جديدة».
- **Reset cycle(now):** empty `visited_pages` and `read_pages`, set `khatma_started_at = now`,
  set `last_page = 1`, call `tracker.resetPage(1)`, navigate to page 1, and recompute the stats.
  Sessions and the archive are untouched.

### 8.2 Juz layout (`data/JuzLayout.kt`, deliberately EVEN, do not "fix")

- Juz 1 = pages 1–21. Juz 2…29 = 20 pages each (juz n starts at `22 + (n−2)*20`). Juz 30 = 582–604 (23 pages).
- `positionOf(page)` → (juz, pageInJuz, pagesInJuz).
- `sections(total)` truncates at the total. Leftover pages beyond 604 form an extra section.

### 8.3 Map screen «خريطة الختمة» (subtitle «كل صفحة في موضعها، وكل لون له معنى»)

- Mode switch: «الأجزاء» (default) / «الصفحات فقط».
- Counts, computed over pages 1…total:
  - `readCount`, `visitedCount`, `visitedOnly = visited − read`, `remaining = total − visited`
  - `readPercent = read*100/total` and `visitedPercent` (integer)
  - `nextUnread` = the first page not in visited.
- **Hero «تقدم القراءة».** Dual track (visited under read). Stats «مقروءة», «زرتها فقط» and
  «المتبقي», each as «{n} صفحة», plus «من أصل {total} صفحة في المصحف».
- **«موضعك الآن»** (subtitle «اضغط أي صفحة في الخريطة للانتقال إليها»). Tiles «الصفحة», «العلامة»
  (gold page or «-») and «التالي» (nextUnread or «اكتملت»). Line:
  «أنت في الجزء {j}، الصفحة {i} من {n}».
- **Legend «مفتاح الخريطة»** (subtitle «الألوان تساعدك على قراءة التقدم بسرعة»). Pills
  «مقروءة», «زرتها», «علامة», «باقية».
- **Juz cards.** Title «الجزء {n}», «صفحات {a}-{b} | {count} صفحة», with a section progress bar.
  - A juz is **collapsed by default only if complete** (all pages read). The user can override per juz.
  - Collapsed text: «مكتمل ومطوي - اضغط لعرض الصفحات» / «مطوي - اضغط لعرض الصفحات».
    A11y: «طي الجزء/فتح الجزء».
  - Expanded: a grid of **10 columns**.
- **Pages-only mode.** Summary «الصفحات فقط» (subtitle «شبكة واحدة متتابعة لكل صفحات المصحف»),
  showing «المقروء {r}٪، والمفتوح {v}٪» with an adaptive grid (min cell 34 pt, spacing 3).
- **Cell state priority:** gold-bookmark page > read > visited > empty.
  - Colours: read = primary/onPrimary, visited = tertiaryContainer, bookmark = secondaryContainer,
    empty = surfaceContainerHigh.
  - Current page gets a 2 pt primary border. Other cells get a 1 pt outlineVariant border.
  - Rounded 7 pt. Page number at 8 sp.
- **Tap** a cell toggles read (`togglePageRead`): marking adds the page to both read and visited;
  unmarking removes it from **both**. **Long-press** jumps to the page.

---

## 9. Backup file format (interchangeable with Android)

Source: `data/backup/BackupJsonCodec.kt`, `BackupModels.kt`, `LocalBackupData.kt`,
`FileBackupRepository.kt`.

### 9.1 Container

- **gzip** (RFC 1952) of UTF-8 JSON. The file is called `mushaf-backup-yyyy-MM-dd-HHmm.json.gz`
  (US locale digits). The MIME type for create is `application/gzip`. Import does **not**
  filter by type (Android uses `*/*`); on iOS use `allowedContentTypes: [.gzip, .data, .json]`
  or `[.item]`.
- Foundation has no gzip writer. `NSData.compressed(using: .zlib)` is **raw deflate**, so you
  must add the 10-byte gzip header (`1f 8b 08 00 00000000 00 ff`, mtime 0), then the deflate
  stream, then CRC32 and ISIZE (little-endian). You can also use a tiny SPM gzip helper. Reading
  must verify the CRC (truncation detection is a design goal).
- Limits:
  - compressed size 1 … **5 MiB** (`5*1024*1024`)
  - expanded size ≤ **25 MiB**
  - sessions ≤ 100 000, khatmas ≤ 10 000, notes ≤ 6 236 + 114
- Errors (Arabic, show verbatim):
  - «حجم ملف النسخة الاحتياطية غير صالح.»
  - «محتوى النسخة الاحتياطية أكبر من الحد الآمن.»
  - «حجم النسخة الاحتياطية أكبر من الحد المدعوم حالياً.» (encode)
  - «تعذر قراءة النسخة الاحتياطية أو أنها غير مكتملة.» (any parse error)

### 9.2 Root object (`schemaVersion` = **1**, exact match required)

| Field | Type | Rule / error |
|---|---|---|
| `schemaVersion` | int | must equal 1, else «إصدار النسخة الاحتياطية غير مدعوم في هذا الإصدار من التطبيق.» |
| `backupId` | string | UUID, non-blank, ≤ 100 chars, else «معرّف النسخة الاحتياطية غير صالح.» |
| `createdAt` | long ms | > 0, else «تاريخ النسخة الاحتياطية غير صالح.» |
| `appVersion` | string | optional, default «غير معروف», cut to 40 chars. iOS: `CFBundleShortVersionString` |
| `deviceName` | string | optional, default «جهاز غير معروف», cut to 80 chars |
| `pageCount` | int | must equal the installed page count (604), else «عدد صفحات النسخة لا يطابق نسخة المصحف المثبتة.» |
| `reading` | object | §9.3 |
| `sessions` | array | required (may be empty). Order written: startedAt DESC |
| `khatmas` | array | required. Order written: completedAt DESC |
| `notes` | array | **optional** on read (older backups); always written |

Android's device name is `Build.MANUFACTURER + MODEL` («جهاز أندرويد» fallback). For iOS,
`UIDevice.current.name` is generic on iOS 16+ without an entitlement. Use the hardware model
(e.g. map `utsname.machine` "iPhone15,2" → "iPhone 14 Pro", or simply `UIDevice.current.model`)
and fall back to «جهاز iOS» (suggested). Cut to 80 chars.

### 9.3 `reading`

```
reading.settings        object (below)
reading.bookmarks       [String]  slot 0  REQUIRED
reading.bookmarks2      [String]  slot 1  REQUIRED
reading.bookmarks3      [String]  slot 2  optional (absent → empty)
reading.bookmarks4      [String]  slot 3  optional
reading.bookmarkNames   [String]  4 entries; optional/short → "" for missing; each cleaned (§5.1)
```

Each bookmark array holds ≤ 16 items, and every item must match `^[0-9]{1,3}:[0-9]{1,3}$`.
Otherwise the error is «تحتوي النسخة على علامة مرجعية غير صالحة.» Arrays are written **sorted**.

### 9.4 `reading.settings`: fields, decode defaults, clamps

Encode **every** field. On decode, a missing field takes the value in this table. **These are
not the install defaults.** They describe what an older backup meant.

| JSON field | Type | Decode default if missing | Clamp/validation |
|---|---|---|---|
| `lastPage` | int | **required** | 1…pageCount, else «موضع القراءة في النسخة غير صالح.» |
| `themeId` | str | `darkTheme==true ? "dark" : "light"` | safeText* |
| `fillScreen` | bool | false | |
| `fillScreenWide` | bool | = fillScreen (decoded) | |
| `visitedPages` | [int] | **required** | ≤ pageCount items, each 1…pageCount; result = visited ∪ read |
| `readPages` | [int] | **required** | same |
| `hiddenButtons` | [str] | **required** | ≤ 100 items |
| `barButtons` | [str] | `["bookmark","fill","hide"]` | ≤ 32 |
| `buttonColors` | [str "id=color"] | [] | ≤ 40 |
| `bigButtons` | bool | false | |
| `showClock` | bool | false | |
| `showSessionTimer` | bool | false | |
| `showSurahNumber` / `showSurahAyahCount` / `showSurahProgress` | bool | false | |
| `showJuzProgressPercent` / `showJuzProgressPages` / `showReadingPosition` | bool | false | |
| `clockColor` / `sessionTimerColor` | str | "muted" | safeText |
| `showButtonPage` | bool | true | |
| `buttonPageColor` | str | "red" | safeText |
| `showHeaderButtonOpacity` | int | 100 | 25…100 |
| `buttonPosFraction` | number (double) | −1.0 | −1…1 |
| `showBottomJuzBar` | bool | false | |
| `bottomJuzBarColor` | str | "blue" | safeText |
| `bottomJuzBarThickness` | int | 4 | 1…24 |
| `bottomJuzBarOpacity` | int | 100 | 0…100 |
| `showTopSurahBar` | bool | false | |
| `topSurahBarColor` | str | "green" | |
| `topSurahBarThickness` / `topSurahBarOpacity` | int | 4 / 100 | 1…24 / 0…100 |
| `showPageSideIndicator` | bool | true | |
| `pageSideIndicatorColor` | str | "green" | |
| `pageSideIndicatorThickness` | int | 4 | 1…24 |
| `pageSideIndicatorLength` | int | 40 | 8…240 |
| `pageSideIndicatorOpacity` | int | 70 | 0…100 |
| `khatmaStartedAt` | long | 0 | ≥ 0, else «تاريخ بداية الختمة غير صالح.» |
| `verticalPaging` | bool | false | |
| `keepScreenOn` | bool | true | |
| `edgeMargin` | str | **"none"** (deliberately not "auto") | safeText |
| `showNoteMarks` | bool | true | |
| `noteMarkOpacity` | int | 45 | 10…100 |
| `hiddenBookmarks` | [int] | [] | keep only 1…3; drop anything else silently |

\*safeText: if the value is blank or longer than 32 chars, use the fallback. Optional bools
use JSON `optBoolean` semantics, so a missing or non-bool value takes the default. String-set
items longer than 100 chars fail with «تحتوي النسخة على نص غير صالح.». Too many items fail with
«تحتوي النسخة على بيانات أكثر من الحد المتوقع.». Pages: «عدد الصفحات في النسخة غير صالح.» /
«تحتوي النسخة على رقم صفحة غير صالح.».

JSON numbers: Android's `org.json` writes `-1.0` as `-1`. The iOS decoder must accept int or
double for `buttonPosFraction`, and must accept ints written as `1.0` gracefully. The iOS
encoder should write integral values as JSON integers (no `.0`) for `createdAt`, ids and pages,
because Android `getLong/getInt` accept both but rule checks elsewhere expect ints.

### 9.5 Arrays

```
sessions[]: { id:long≥0, startedAt:long≥0, endedAt:long≥0, startPage:1…N, endPage:1…N,
              pagesRead:0…N, durationMs:0…(endedAt−startedAt) }   // durationMs optional → interval
            error: «تحتوي النسخة على جلسة قراءة غير صالحة.» / «معرّف جلسة القراءة غير صالح.»
khatmas[]:  { id:long≥0, completedAt:long≥0, startedAt:long≥0, durationDays:int≥0, pagesRead:0…N }
            error: «تحتوي النسخة على سجل ختمة غير صالح.» / «معرّف الختمة غير صالح.»
notes[]:    { surah:int, ayah:int (0 = surah note), text:non-blank ≤10000, createdAt:long≥0, updatedAt:long≥0 }
            unique (surah,ayah) else «تحتوي النسخة على ملاحظتين في الموضع نفسه.»
            invalid → «تحتوي النسخة على ملاحظة غير صالحة.»
```

Important: `durationMs` must be ≤ `endedAt − startedAt`. Note that the tracker guarantees this
through `endedAt = max(lastReadAt, startedAt + accumulatedMs)`.

### 9.6 Example (pretty-printed, before gzip)

```json
{
  "schemaVersion": 1,
  "backupId": "3f0c5a2e-8d7b-4a51-9a35-0f6f3c1e2b77",
  "createdAt": 1795862400000,
  "appVersion": "0.23.0",
  "deviceName": "iPhone 15",
  "pageCount": 604,
  "reading": {
    "settings": {
      "lastPage": 42, "themeId": "light", "fillScreen": true, "fillScreenWide": true,
      "visitedPages": [1, 2, 3, 42], "readPages": [1, 2],
      "hiddenButtons": [], "barButtons": ["bookmark", "fill", "hide"], "buttonColors": ["fill=red"],
      "bigButtons": true, "showClock": false, "showSessionTimer": true,
      "showSurahNumber": false, "showSurahAyahCount": false, "showSurahProgress": false,
      "showJuzProgressPercent": false, "showJuzProgressPages": false, "showReadingPosition": false,
      "clockColor": "muted", "sessionTimerColor": "muted",
      "showButtonPage": true, "buttonPageColor": "red", "showHeaderButtonOpacity": 100,
      "buttonPosFraction": -1,
      "showBottomJuzBar": true, "bottomJuzBarColor": "red", "bottomJuzBarThickness": 4, "bottomJuzBarOpacity": 100,
      "showTopSurahBar": true, "topSurahBarColor": "green", "topSurahBarThickness": 4, "topSurahBarOpacity": 100,
      "showPageSideIndicator": true, "pageSideIndicatorColor": "green",
      "pageSideIndicatorThickness": 4, "pageSideIndicatorLength": 40, "pageSideIndicatorOpacity": 70,
      "khatmaStartedAt": 1793000000000, "verticalPaging": false, "keepScreenOn": true,
      "edgeMargin": "auto", "showNoteMarks": true, "noteMarkOpacity": 45, "hiddenBookmarks": [2]
    },
    "bookmarks": ["2:255"], "bookmarks2": [], "bookmarks3": ["18:1"], "bookmarks4": [],
    "bookmarkNames": ["", "الحفظ", "", ""]
  },
  "sessions": [
    { "id": 7, "startedAt": 1795858800000, "endedAt": 1795859700000, "startPage": 40,
      "endPage": 42, "pagesRead": 3, "durationMs": 840000 }
  ],
  "khatmas": [
    { "id": 1, "completedAt": 1793000000000, "startedAt": 1790400000000, "durationDays": 30, "pagesRead": 604 }
  ],
  "notes": [
    { "surah": 2, "ayah": 255, "text": "آية الكرسي", "createdAt": 1795000000000, "updatedAt": 1795000000000 }
  ]
}
```

### 9.7 Restore = MERGE (`BackupMerge.merge(local, incoming, takeDisplaySettings)`)

Restore never replaces wholesale. The decoded snapshot is merged with a fresh local snapshot.
The result is then written in one transaction: delete all sessions, khatmas and notes, insert
the merged ones, then write all prefs. If anything fails, roll back to the previous state and
raise «تعذر استعادة البيانات المحلية؛ لم تكتمل العملية.». One process-wide lock covers both the
snapshot and the merge (iOS: an `actor`).

- **Sessions:** local ∪ incoming. Identity = (`startedAt`, `endedAt`). Local rows keep their
  ids. Added rows get id 0, which means a fresh autoincrement id. Sort startedAt DESC.
- **Khatmas:** identity = (`completedAt`, `startedAt`). Same id rule. Sort completedAt DESC.
- **Notes:** one per (surah, ayah). If both sides have one, keep the larger `updatedAt`. Sort by surah, ayah.
- **Bookmarks:** per slot, incoming if non-empty, else local. **Names:** per slot, incoming
  if non-blank, else local.
- **Settings base:** `takeDisplaySettings ? incoming.settings : local.settings`. Then override:
  - `lastPage` ← incoming.lastPage (always)
  - `visitedPages`, `readPages`, `khatmaStartedAt` ← the result of `mergeProgress`.
- **`mergeProgress(local, incoming, mergedKhatmas)`:**
  - If incoming has no visited and no read pages, keep local. If local has neither, take incoming.
  - `lastCompletion = max(completedAt of merged khatmas)` or 0.
  - A side is "finished" if `0 < startedAt < lastCompletion`.
  - If only local is finished, take incoming. If only incoming is finished, keep local.
  - Otherwise: read = union, visited = union ∪ read, startedAt = min of the non-zero starts (else 0).
- **The returned snapshot carries incoming's** `backupId`, `createdAt`, `appVersion` and `deviceName`.
- **After a restore the VM:**
  - applies the display settings and hidden bookmarks
  - sets `khatmaStartedAt` (now if 0), bookmarks, names, visited and read
  - sets `lastPage = clamp(lastPage, 1, N)`
  - reloads the sessions, khatmas and stats
  - calls `tracker.reset(lastPage)` and navigates to `lastPage`.
- **«استعادة إعدادات العرض أيضاً»** (subtitle «الألوان وأزرار الشريط وطريقة عرض الصفحة»)
  defaults to **true** for a file, and for a cloud backup to `backup.fromThisDevice`.

---

## 10. Backup UI and cloud backup

### 10.1 Backup screen

The screen title is «النسخ الاحتياطي» (subtitle «في حسابك السحابي أو في ملف تختاره»). Tabs are
«النسخ» and «السجل» (sync history, §11.5). The cloud list refreshes whenever the screen opens
with a signed-in user.

- File section «النسخ في ملف»:
  - Buttons «حفظ نسخة إلى ملف» and «استعادة من ملف».
  - Last line «آخر نسخة: {date}» or «لم تُحفظ نسخة بعد».
  - Progress «جارٍ ضغط البيانات وحفظها…» / «جارٍ التحقق من الملف واستعادته…».
  - Success «حُفظت النسخة في «{fileName}».» / «اكتملت الاستعادة من نسخة {yyyy/MM/dd HH:mm} ({deviceName}).»
  - Generic error «تعذر إكمال العملية. أعد المحاولة باختيار الملف مرة أخرى.»
  - Open/save errors: «تعذر فتح الملف المحدد للكتابة.», «تعذر حفظ النسخة في الموقع المحدد. اختر موقعاً آخر ثم أعد المحاولة.»,
    «تعذر فتح الملف المحدد للقراءة.», «تعذر قراءة الملف المحدد. تأكد أنه ملف نسخة احتياطية من هذا التطبيق.»,
    «حجم الملف المحدد أكبر من الحد الآمن للنسخ الاحتياطي.»
- Before export or import, call `checkpointForBackup()`: end the current session and await all
  pending writes.
- Restore dialog title: «استعادة هذه النسخة؟». Body text includes «تُضاف جلسات القراءة والختمات إلى ما على هذا الجهاز دون حذف شيء، وتنتقل إلى موضع القراءة والعلامات المحفوظة في النسخة.»
- iOS: `.fileExporter(document: BackupDocument(data), contentType: .gzip, defaultFilename:)`
  and `.fileImporter(allowedContentTypes:)`. Call `startAccessingSecurityScopedResource()` when
  reading. Cap the read at 5 MiB.

### 10.2 Firebase services

- **Firebase Auth**, Email/Password provider only.
- **Cloud Firestore**, with an in-memory cache only (`MemoryCacheSettings`). iOS:
  `settings.cacheSettings = MemoryCacheSettings()`.
- No Storage, no Functions, no Analytics.
- Emulator in debug: Firestore 8080, Auth 9099.
- If no Firebase config is present, `available = false` and the cloud section is hidden.
- Rules file: `mushaf_app/firestore.rules`. Deploy the same rules; iOS writes must satisfy them,
  including **types** (see §10.3).

### 10.3 Firestore layout

```
users/{uid}                    { username: string ≤40, createdAt: int }
users/{uid}/backups/{backupId} { createdAt:int, deviceId:string≤64, deviceName:string≤80,
                                 appVersion:string≤40, schemaVersion:int, sizeBytes:int≤900000, auto:bool }
users/{uid}/payloads/{backupId}{ data: bytes ≤900000 }   // the exact gzip file bytes (Firestore Blob / iOS Data)
users/{uid}/devices/{deviceId} { deviceName, seenAt: TIMESTAMP (serverTimestamp), page?:int, pageAt?:int,
                                 bookmarkKey?:string≤16|null, bookmarkPage?:int|null, bookmarkAt?:int }
users/{uid}/marks/{uuid}       { verseKey:string≤16, page:int, at:int, deviceId, deviceName }
users/{uid}/khatmas/{k-<completedAt>-<startedAt>} { completedAt, startedAt, durationDays, pagesRead :int, deviceId, deviceName }
```

`backupId` = snapshot UUID. Backups are create-only, with no update rule. Every number is an
**int**. In Swift, pass `Int`/`Int64`, never `Double`, or the rules reject the write. `seenAt`
must be `FieldValue.serverTimestamp()`.

### 10.4 Username → auth email (`CloudUsername.kt`): frozen, must match bit-for-bit

- Validation:
  - trim, then count code points
  - < 3 → «اكتب اسماً من ٣ أحرف على الأقل.»
  - > 24 → «الاسم أطول من ٢٤ حرفاً.»
  - any whitespace → «لا يقبل الاسم المسافات؛ استعمل _ أو - بدلاً منها.»
  - only letters, digits, `_ . -` and non-spacing marks (Mn) are allowed, else «يقبل الاسم الحروف والأرقام و _ . - فقط.»
  - at least one letter, else «يجب أن يحتوي الاسم على حرف واحد على الأقل.»
- Password: 8…128 chars. Short → «كلمة المرور قصيرة؛ اكتب ٨ أحرف على الأقل.». Long → «كلمة المرور أطول من الحد المسموح.».
- `canonical(name)`: `NFKC(trim(name))`, then for each UTF-16 char:
  - `٠–٩` (U+0660–0669) and `۰–۹` (U+06F0–06F9) → ASCII digits
  - `أ إ آ ٱ` → `ا`; `ى ئ` → `ي`; `ؤ` → `و`; `ة` → `ه`
  - `ـ` (tatweel) → dropped; any char with Unicode category **Mn** → dropped; else kept
  - finally `lowercased()` (ROOT/POSIX locale).
- `email = sha256Hex(UTF8(canonical)).prefix(40) + "@natlu.example.com"` (lowercase hex).
- Test vector: `email("1") == "6b86b273ff34fce19d6b804eff5a3f5747ada4ea@natlu.example.com"`.
  `email("أحمد") == email("احمد")`, `email("مُحَمَّد") == email("محمد")`,
  `email("فاطمة") == email("فاطمه")`, `email("  Ahmed ") == email("ahmed")`,
  `email("قارئ١٢٣") == email("قارئ123")`.
- Swift: use `precomposedStringWithCompatibilityMapping` (NFKC). Iterate `unicodeScalars`
  (the same for BMP) and check `properties.generalCategory == .nonspacingMark`. Use
  `lowercased()` (locale-independent) and CryptoKit `SHA256`.
- **Sign up:**
  1. Validate.
  2. `createUser(email, password)`.
  3. Set `users/{uid} = {username: trimmedDisplay, createdAt: now}`.
  4. Store `cloud_username` and set `cloud_auto_backup = true`.
  5. Schedule the daily backup.
  6. Checkpoint, then **upload one manual backup immediately**, and record backup health as success.
  7. List the backups and sync the reading.
  8. Show «أُنشئ حسابك «{name}» وحُفظت أول نسخة. احفظ كلمة المرور جيداً.»
- **Sign in:**
  1. Trim; an empty name or password → «اكتب الاسم وكلمة المرور.»
  2. `signIn(email(typed), pw)`.
  3. The display name = `users/{uid}.username` from the server, or the typed name if that is missing.
  4. Set the account, schedule, list, and sync.
  5. Show «مرحباً {name}. لا توجد نسخ في حسابك بعد.» or «مرحباً {name}. اختر نسخة لاستعادتها على هذا الجهاز.»
- **Sign out:** cancel the schedule, `auth.signOut()`, `setCloudAccount(null)`,
  `syncStore.forgetAccount()`, clear the health store, reset the UI.
- **Reconcile at start:** if `cloud_username` is set but there is no Firebase user, forget the
  account. iOS extra: Firebase Auth persists in the Keychain across reinstalls while
  UserDefaults does not. On first launch, if there is a user but no `cloud_username`, call
  `signOut()`.
- Auth error mapping:

  | Error | Message |
  |---|---|
  | emailAlreadyInUse | «هذا الاسم مستخدم من قبل؛ اختر اسماً آخر.» |
  | weakPassword | «كلمة المرور ضعيفة؛ اختر كلمة أطول.» |
  | wrongPassword / invalidCredential / userNotFound | «الاسم أو كلمة المرور غير صحيحة.» |
  | requiresRecentLogin | «سجّل الخروج ثم الدخول من جديد، وأعد المحاولة.» |
  | operationNotAllowed | «الدخول بكلمة مرور غير مفعّل في مشروع فايربيس.» |
  | Firestore permissionDenied / unauthenticated | «رفض الخادم العملية. سجّل الدخول من جديد ثم أعد المحاولة.» |
  | no current user | «انتهت جلسة الدخول؛ سجّل الدخول من جديد.» |
  | Firebase not configured | «النسخ السحابي غير متاح في هذه النسخة من التطبيق.» |
  | anything else | «تعذر إكمال العملية. أعد المحاولة بعد قليل.» |

### 10.5 Upload, list, restore, delete, retention

- Every remote call has a **30 s timeout**.
  - If there is no network at all (iOS: `NWPathMonitor.currentPath.status != .satisfied`),
    fail immediately with the offline error «تعذر الاتصال بالخادم. تأكد من اتصالك بالإنترنت ثم أعد المحاولة.»
  - A timeout → offline error.
- **Upload(auto):**
  1. Take a snapshot.
  2. `fingerprint` = SHA-256 hex of `encode(snapshot with backupId="-", createdAt=1, appVersion="", deviceName="")`.
     It is device-local, so it only has to be deterministic on iOS: sorted keys, gzip mtime 0.
  3. If `auto` and the fingerprint equals the stored one, skip the upload (just prune) and return nil.
  4. Encode. If the result is > **900 000** bytes → «النسخة أكبر من حد الحفظ السحابي. احفظها في ملف بدلاً من ذلك.»
  5. In one batch, write `backups/{id}` (meta) and `payloads/{id}` (`data`).
  6. Store `cloud_last_upload_at = createdAt` and the fingerprint, then prune.
  7. A manual upload shows «حُفظت نسخة جديدة في حسابك.»
- **List:** `backups` from SERVER, newest first, with `fromThisDevice = deviceId == cloud_device_id`.
  Missing `createdAt` → skip the document. The list is pruned as it is shown.
- **Retention** (`CloudBackupRetention`): KEEP_DAYS = **7**, MAX_PER_DEVICE = **30**.
  - Group by deviceId and sort newest first.
  - Within a group, index 0 (the device's newest) is **always kept**.
  - Any other copy is erased if `createdAt < now − 7 d` OR `index ≥ 30`.
  - Erase in batches of 200 ids; each id deletes both the meta and the payload document.
  - A failed prune is ignored silently.
- **Delete one:**
  - Refuse if it is the account's newest (re-fetched from the server) with «لا يمكن حذف أحدث نسخة في حسابك.»
  - The UI also hides delete on «أحدث نسخة».
  - Success: «حُذفت النسخة من حسابك.»
  - Confirm dialog: «حذف هذه النسخة؟» / «تُحذف من حسابك نهائياً ولا يمكن استرجاعها. بياناتك على هذا الجهاز لا تتأثر.»
- **Restore:**
  1. Get `payloads/{id}.data` from SERVER. If it is missing → «لم تعد هذه النسخة موجودة في حسابك.»
  2. Decode, then merge (§9.7).
  3. Show «اكتملت الاستعادة من نسخة {date} ({deviceName}).»
- Busy labels:
  - «جارٍ تسجيل الدخول…», «جارٍ إنشاء الحساب وحفظ أول نسخة…»
  - «جارٍ تحميل النسخ…», «جارٍ رفع النسخة…», «جارٍ حذف النسخة…»
  - «جارٍ تنزيل النسخة ودمجها…», «جارٍ حذف الحساب…»
- Cloud section strings:
  - Title «النسخ السحابي» / «النسخ في حسابك», intro «انتقل بين جوالك وجهازك اللوحي باسم وكلمة مرور.»
  - Form: «الاسم», «كلمة المرور», «تأكيد كلمة المرور», «الكلمتان غير متطابقتين.», «حساب جديد» / «لدي حساب», «إنشاء الحساب» / «دخول»
  - Password warning: «لا نطلب بريداً ولا رقم جوال، لذلك لا يمكن استعادة كلمة المرور إن نُسيت. اكتبها في مكان آمن.»
  - Signed-in header «مسجّل باسم «{name}»», button «خروج», toggle «نسخ تلقائي يومي» with
    «مرة في اليوم عند توفر الإنترنت، ويُتخطى اليوم الذي لا جديد فيه.»
  - Upload button «نسخ إلى السحابة الآن»; badges «تلقائية» / «يدوية» / «أحدث نسخة»; «{device} (هذا الجهاز)»
  - Retention note «تُحفظ نسخ آخر ٧ أيام وتُحذف الأقدم تلقائياً، وتبقى أحدث نسخة من كل جهاز. ولا يمكن حذف أحدث نسخة في حسابك.»
  - Empty list «لا توجد نسخ في حسابك بعد.»; list button «تحديث القائمة»

### 10.6 Daily auto backup

- Android: a periodic job every **1 day**. Constraints: network CONNECTED and battery not low.
  **Initial delay 6 h** (a device that just signed in usually came to restore). Exponential
  backoff of 30 min. Policy KEEP.
- The job runs only if signed in and `cloud_auto_backup`. It calls `upload(auto: true)`.
  - Success (including "nothing new") → `recordSuccess(BACKUP)`.
  - Offline → retry.
  - Refusal → `recordRefused(BACKUP, msg)` and fail (tomorrow's run tries again).
- iOS:
  - Register `BGAppRefreshTask` id `<bundle>.cloud-backup`. Submit with
    `earliestBeginDate = now + 6h` after sign-in, then `now + 24h` after each run.
  - Use `BGProcessingTaskRequest(requiresNetworkConnectivity: true)` if you prefer.
  - BG execution is not guaranteed, so **also** check on every foreground: if signed in &&
    autoBackup && `now − max(backup_last_ok_at, cloud_last_upload_at) ≥ 24h`, run
    `upload(auto:true)` quietly.
  - Toggling auto off cancels the task request.

### 10.7 Account deletion

Button «حذف الحساب ونسخه». Dialog «حذف الحساب نهائياً؟» with the body «يُحذف حسابك وكل نسخه
من الخادم ولا يمكن التراجع. بياناتك على هذا الجهاز لا تتأثر.», the field «كلمة المرور للتأكيد»
and the button «حذف نهائي». Steps:

1. Reauthenticate with `EmailAuthProvider.credential(email: user.email, password)`.
2. Erase every `backups` id, which also removes `payloads` with the same ids.
3. Delete all docs in `devices`, `marks` and `khatmas`, in batches of 400.
4. Delete `users/{uid}`, then `user.delete()`.
5. `setCloudAccount(null)`, cancel the schedule, forget the sync account, and clear health.

Message: «حُذف حسابك وجميع نسخه من الخادم. بياناتك على هذا الجهاز باقية كما هي.».
Off-app path (docs/delete-account.html): email info@cdit.co with subject «حذف حساب نتلو»,
handled within 30 days. The iOS app must keep the in-app path (App Store guideline 5.1.1(v)).

---

## 11. Reading sync between devices (`data/sync/*`)

It works only when signed in to the cloud account. Nothing here moves the reader on its own:
a newer place elsewhere is only *offered*.

### 11.1 Clock correction

On every push or sync:

1. Write `devices/{deviceId}` = `{deviceName, seenAt: serverTimestamp}` (merge).
2. Read it back from the server.
3. `offset = serverAt − (sentAt + (receivedAt − sentAt)/2)`, saved as `clock_offset`.

Every uploaded time is `localTime + offset`.

### 11.2 Local recording

- **Page turn:** `onPageVisible(p)`. If `p != lastPage`, set `page_at = now`. Reopening on the
  saved page does not count.
- **Gold bookmark change:** `recordBookmark(key?, page?, now)`.
  - Set `bookmark_at = now`.
  - Set or remove `bookmark_key` and `bookmark_page`.
  - If it was set, append `PendingMark(uuid, key, page, now)` to the outbox, keeping the newest 99 plus the new one.
  - Then enqueue a push.
- Completing a khatma enqueues a push.
- App background → enqueue a push. The page time stays the time of the turn; it is not "now".

### 11.3 Push

Steps: `measureClock`, then the three writes below.

- **pushPlace:** merge into `devices/{id}`:
  - always `deviceName` and `seenAt`
  - if `page_at > 0`: `page = settings.lastPage` and `pageAt = page_at + offset`
  - if `bookmark_at > 0`: `bookmarkKey`, `bookmarkPage` (may be **null** when cleared) and `bookmarkAt`.
- **pushOutbox:** one batch setting `marks/{mark.id}` = `{verseKey, page, at: at+offset, deviceId, deviceName}`,
  then remove those ids from the outbox.
- **pushKhatmas:** every local khatma whose `k-{completedAt}-{startedAt}` is not in
  `uploaded_khatmas` → set `khatmas/{id}`, then add the ids.

### 11.4 Sync (pull)

Runs on foreground (if signed in), on sign-in/up, on «مزامنة الآن», and when the history tab opens.

1. Push.
2. **pullKhatmas:** read all remote khatmas and `mergeKhatmas(local, remote)` (§9.7 identity).
   Insert the new ones and add all remote ids to `uploaded_khatmas`.
3. Fetch the devices and set `last_sync_at`.
4. Compute the offer with `ReadingSync.elsewhere(...)`:
   - `localLatestAt = max(page_at, bookmark_at) + offset` (0 if both are 0).
   - Consider each other device.
     - `page` qualifies if `pageAt > localLatestAt && page != currentPage`.
     - `bookmark` qualifies if `bookmarkAt > localLatestAt && key != nil && key != localGoldKey`.
   - If both qualify and are on the same page, keep only the bookmark.
   - Pick the device whose `max(at)` is newest.
   - `key = "{deviceId}@{maxAt}"`. If it equals `dismissed`, there is no offer.
5. Health: success → `recordSuccess(SYNC)`. A non-offline error → `recordRefused(SYNC, msg)`.
   Only a user-asked sync shows the error (fallback «تعذرت المزامنة. أعد المحاولة بعد قليل.»).

Offer banner: «قرأتَ على {deviceName} بعد آخر قراءة هنا», with rows «العلامة: {place}» and
«آخر صفحة: {place}», the buttons «انتقل», and «ليس الآن» (dismiss → save the key).
- Going there navigates to the page and flashes the verse if it is a bookmark.
- It **never sets a bookmark**, and it dismisses the offer.
- Place label: bookmark «{surah} {ayah} · ص {p}», page «ص {p} · {surahOfPage}».

### 11.5 History tab «السجل»

`history()` reads the marks and deletes stale ones:

- `KEEP_MARK_DAYS = 7`.
- For each device, keep the newest; erase the others older than `now + offset − 7d`.
- Delete in batches of 400. Failures are ignored.

The tab then shows the devices, the marks (DESC) and the khatmas (DESC). Strings:

- «المزامنة بين أجهزتك», «جارٍ المزامنة…», «آخر مزامنة: {relative}», «لم تتم مزامنة بعد», «مزامنة الآن»
- Explainer «تُرسل العلامة فور وضعها، وإن لم يكن هناك اتصال تُرسل تلقائياً حين يعود. وعند فتح التطبيق يُعرض عليك المكان الأحدث من جهازك الآخر دون أن يضع علامة.»
- Devices: «أين وقفت على أجهزتك», «{name} (هذا الجهاز)», «لم يُسجَّل أي جهاز بعد.», «لا شيء بعد.»
- Marks: «العلامات المرجعية» with «آخر ٧ أيام، وتبقى أحدث علامة من كل جهاز.» and «لم تضع علامة منذ تسجيل الدخول.»
- Khatmas: «الختمات المكتملة» with «ختمة {yyyy/MM/dd}» / «في {n يوم} · …» and «لا ختمات مكتملة في حسابك بعد.»
- Signed out: «سجل القراءة بين أجهزتك» / «سجّل الدخول من تبويب «النسخ» لتظهر هنا علاماتك وختماتك ومكان وقوفك على كل جهاز.»
- `relativeTime`:
  - < 1 min «الآن»
  - «قبل {n دقيقة|دقيقتين|n دقائق}»
  - hours, the same pattern with ساعة/ساعتين/ساعات
  - days < 7, the same pattern with يوم/يومين/أيام
  - otherwise `yyyy/MM/dd HH:mm`
- `arabicCount(n)`: 1 → one, 2 → two, 3…10 → «{n} few», else «{n} one».

### 11.6 Cloud health alerts (`CloudHealth`)

| Case | Title | Detail |
|---|---|---|
| Sync refused (`sync_refused_at > 0`) | «تعذّرت مزامنة القراءة» | «{msg or رفض الخادم العملية.} بدأت المشكلة {relative}.» |
| Sync stalled (oldest outbox item ≥ **24 h**) | «علامات لم تصل إلى جهازك الآخر» | «{علامة واحدة\|علامتان\|n علامات (3–10)\|n علامة} لم تُرسل بعد، أقدمها {relative}. تحقّق من اتصالك بالإنترنت.» |
| Backup refused | «تعذّر النسخ السحابي» | as for sync refused |
| Backup stalled (autoBackup and `max(lastOk, lastUpload) > 0` and age ≥ **3 days**) | «لم يكتمل النسخ التلقائي» | «آخر نسخة ناجحة {relative}. تحقّق من اتصالك بالإنترنت، أو انسخ الآن.» |

Alerts show only when signed in. The bottom bar offers «لاحقاً» (hide until the next
foreground), «التفاصيل» and «أعد المحاولة». Retry means sync-now or backup-now.

**Failure classification** (`CloudFailures.verdict`), in order:

1. A network failure → transient.
2. No validated internet → transient (iOS: path not satisfied).
3. Too many requests → transient.
4. A Firestore code in {CANCELLED, UNKNOWN, DEADLINE_EXCEEDED, RESOURCE_EXHAUSTED, ABORTED,
   INTERNAL, UNAVAILABLE} → transient.
5. Anything else → **refused**.

Transient messages: too many requests → «محاولات كثيرة متتالية؛ انتظر قليلاً ثم أعد المحاولة.»;
RESOURCE_EXHAUSTED → «الخدمة مشغولة حالياً؛ أعد المحاولة لاحقاً.»; otherwise the offline message.

iOS push scheduling:

- Push at once if the path is satisfied. Otherwise keep a "push pending" flag and push when
  `NWPathMonitor` reports satisfied.
- On `.background`, wrap the push in `beginBackgroundTask`.
- Also try on the next foreground and in the BG refresh task.
- Serialise pushes so a run started before a change is followed by another one (Android uses APPEND_OR_REPLACE).

---

## 12. "What's new" card

`WhatsNew.RELEASE = 68`. If `whats_new_seen < RELEASE`, the card shows only when the app was
*updated* (`lastUpdateTime > firstInstallTime`). A fresh install just stores RELEASE.

- iOS: store the last seen bundle build. With no previous value, treat it as a fresh install.
- Card title «ما الجديد في هذا الإصدار». The items link to `https://zahmee.github.io/quran/features/{slug}.html`.
  The full log is at `.../features/whats-new.html`.
- The current items are about «آناء» (slug `anaa`).
- Link failure: «تعذّر فتح الشرح: لا يوجد على الجهاز متصفح يفتح الروابط.»

---

## 13. In-app update check (Play flexible update → App Store lookup)

Android constants (keep them):

- `CHECK_INTERVAL_MS = 24h`: automatic nudge at most daily.
- `SNOOZE_MS = 7d` after «لاحقاً» for the same version.
- `NUDGE_ANYWAY_DAYS = 14`: if the update has been out ≥ 14 days, ask again even when snoozed.

States: Idle, Checking, Available(version), Downloading(%), ReadyToInstall, UpToDate (manual
only), Unavailable, UpdateFailed, StoreUnreachable. Automatic checks fail silently; manual
checks always answer.

iOS port:

- On foreground: if `now − update_checked_at ≥ 24h`, GET `https://itunes.apple.com/lookup?bundleId={id}&country=sa`.
  Store `update_checked_at`. Compare `results[0].version` with `CFBundleShortVersionString`
  semantically.
- Staleness = days since `currentVersionReleaseDate`.
- Snoozed if `update_dismissed_version == remoteVersion` (store as a String on iOS, or a
  build-number Int) and `now − dismissed_at < 7d` and staleness < 14.
- Banner: «يتوفّر إصدار جديد من التطبيق», buttons «تنزيل التحديث» (opens
  `itms-apps://apps.apple.com/app/id{appId}` with `SKStoreProductViewController` as an
  alternative) and «لاحقاً» (dismiss → snooze).
- Downloading and ReadyToInstall («جارٍ تنزيل التحديث…», «التحديث جاهز للتثبيت»,
  «إعادة التشغيل والتثبيت») **do not exist on iOS**. Drop them. Map failures to
  «تعذّر بدء التحديث» / «إعادة المحاولة».
- Settings has a manual "check for updates" that reports UpToDate / Unavailable.
- Note: the Android app claims it needs no network for update checks (IPC to Play). The iOS
  lookup is a network call, so mention it in the privacy policy.

---

## 14. Test checklist to port (from `app/src/test/.../data/`)

| Test | Pins |
|---|---|
| `ReadingSessionTrackerTest` | pause/resume, 20 s dwell, hidden jumps, sessions under 1 s, wall-clock changes, khatma reset dwell |
| `DayGridTest` | DST-safe days |
| `JuzLayoutTest` | even split |
| `BackupJsonCodecTest` | round trip; repair read⊄visited; rejection cases; slots 3/4 optional; names; notes; hidden bookmarks |
| `BackupMergeTest` | §9.7 rules |
| `CloudUsernameTest` | §10.4 folding and the frozen vector |
| `CloudBackupRetentionTest` | §10.5 |
| `CloudFailuresTest` | §11.6 classification |
| `CloudHealthTest` | thresholds |
| `ReadingSyncTest` | `elsewhere`, `staleMarks`, `clockOffset` |
| `RetiredBookmarkButtonTest` | §5.4 |
| `DefaultsMigrationTest` | not needed on iOS |

Strongly recommended:

- A **cross-platform fixture test**: commit a real Android-produced `.json.gz` to the iOS test
  bundle and assert that it decodes and merges.
- An iOS-encoded file decoded by the Android codec, run once manually.

Not related to this scope: `BACKUP_README_AR.md` describes a PowerShell script that archives
the *source project*. It is not the in-app backup.
