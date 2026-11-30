# 02 — Content, Tafsir, Search, Packs, Notes, Anaa (porting spec)

Source of truth: Android app `نتلو` v0.23.0 (versionCode 68), repo `/Users/zahmee/Documents/quran_android`
(read-only). Paths below are relative to `mushaf_app/app/src/main/java/com/mushaf/reader/` unless they
start with `assets/` (= `mushaf_app/app/src/main/assets/`) or `tools/` (= `mushaf_app/tools/`).

Everything here is offline except the pack catalog and pack downloads.

General rules that apply to every section:

- **Arabic digits.** Every number the UI shows goes through `toArabicDigits()`: `0-9 → ٠١٢٣٤٥٦٧٨٩`
  (U+0660..U+0669), other chars untouched.
- **String indexing.** Kotlin `String` indices are UTF‑16 code units. All character offsets stored or
  computed here (search highlight ranges, regex positions) are UTF‑16 offsets. In Swift, do the search
  scan on `[UInt16]` (or `Array(s.utf16)`) / `[Unicode.Scalar]`, never on `Character` (grapheme clusters
  merge Arabic letters with following combining marks and break `contains`/offsets). Map highlight
  ranges to `AttributedString` via `NSRange` (UTF‑16).
- After folding (below), the whole corpus contains only U+0621..U+064A and ASCII space (verified), so in
  folded strings one scalar = one UTF‑16 unit.
- The whole UI is RTL Arabic.

---

## 1. Ayah text (Uthmani + imlaa'i)

The ayah text is **not** in the SQLite DBs. It is in `assets/data/ayah_regions.json` (4.8 MB), one record
per ayah (6236), in mushaf order:

```json
{ "coordinate_space": {"image_width":1106,"image_height":1789}, "params": {...},
  "records": [ { "page":2, "verse_key":"2:1", "surah_number":2, "surah_name_ar":"البقرة",
     "surah_name_en":"Al-Baqarah", "ayah_number":1, "text_uthmani":" الٓمٓ", "text_imlaei":"الم",
     "juz":1, "hizb":1, "rub":1, "is_sajdah":false, "sajdah_number":null,
     "center_x":759.0, "center_y":905.5, "rects":[...] }, ... ] }
```

- `text_uthmani`: fully vocalised Uthmani script (Quran.com API v4). This is the **only** text ever shown
  (result rows, note quotes, Sa'di Quran blocks are their own). It contains standalone waqf signs as
  separate space‑separated tokens, and 110 records start with a leading space (e.g. `" الٓمٓ"`). Only
  ASCII space is used as whitespace.
- `text_imlaei`: standard (imlaa'i) orthography — **search only, never displayed**.
- `surah_name_ar` is the bare name without «سورة» (e.g. «البقرة»); UI prepends «سورة ».
- Swift model `AyahMarker` mirrors these fields (page, verseKey, surahNumber, surahNameAr, surahNameEn,
  ayahNumber, textUthmani, textImlaei, juz, hizb, rub, isSajdah, sajdahNumber, centerX, centerY, rects).
  Rects/center are covered by the page spec, not here.

---

## 2. Bundled SQLite databases (ship as-is, open read-only)

Both are Room-generated but plain SQLite (no `room_master_table`). On iOS copy into the bundle and open
with `SQLITE_OPEN_READONLY` (e.g. URI `file:…?immutable=1`). Android names the file with a version suffix
so an update replaces it (`quran_content_v1..v3.db`, `center_extras_v1..v3.db` are retired and deleted);
on iOS reading straight from the bundle makes that unnecessary.

### 2.1 `assets/databases/quran_content_v4.db` (18.4 MB)

| table | rows |
|---|---|
| content_meta | 30 |
| tafsir_ayah (Muyassar) | 6236 |
| gharib_entry (word meanings) | 11372 |
| gharib_ayah_map | 11375 |
| tafsir_passage (Sa'di + Mukhtasar) | 14790 (saadi 8554, mukhtasar 6236) |
| tafsir_ayah_group | 12472 (6236 per source) |
| ayah_nozool (occasions of revelation) | 200 |
| sqlite_stat1 | 10 |

Schema (exact):

```sql
CREATE TABLE content_meta (key TEXT NOT NULL, value TEXT NOT NULL, PRIMARY KEY(key));
CREATE TABLE tafsir_ayah (verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL,
  source_id INTEGER NOT NULL, text_html TEXT NOT NULL, PRIMARY KEY(verse_key));
CREATE UNIQUE INDEX index_tafsir_ayah_surah_number_ayah_number ON tafsir_ayah (surah_number, ayah_number);
CREATE TABLE gharib_entry (id INTEGER NOT NULL, surah_number INTEGER NOT NULL, ayah_start INTEGER NOT NULL,
  ayah_end INTEGER NOT NULL, entry_index INTEGER NOT NULL, word TEXT NOT NULL, meaning TEXT NOT NULL,
  source_text TEXT NOT NULL, PRIMARY KEY(id));
CREATE TABLE gharib_ayah_map (verse_key TEXT NOT NULL, entry_id INTEGER NOT NULL, sort_order INTEGER NOT NULL,
  PRIMARY KEY(verse_key, entry_id));
CREATE INDEX index_gharib_ayah_map_verse_key_sort_order ON gharib_ayah_map (verse_key, sort_order);
CREATE TABLE tafsir_passage (source_id TEXT NOT NULL, row_id INTEGER NOT NULL, group_id INTEGER NOT NULL,
  surah_number INTEGER NOT NULL, from_ayah INTEGER NOT NULL, to_ayah INTEGER NOT NULL, kind TEXT NOT NULL,
  text TEXT NOT NULL, notes TEXT NOT NULL, PRIMARY KEY(source_id, row_id));
CREATE INDEX index_tafsir_passage_source_id_group_id ON tafsir_passage (source_id, group_id);
CREATE TABLE tafsir_ayah_group (source_id TEXT NOT NULL, verse_key TEXT NOT NULL, group_id INTEGER NOT NULL,
  PRIMARY KEY(source_id, verse_key));
CREATE TABLE ayah_nozool (verse_key TEXT NOT NULL, text TEXT NOT NULL, notes TEXT NOT NULL, PRIMARY KEY(verse_key));
```

`verse_key` everywhere is `"<surah>:<ayah>"`, e.g. `"2:255"`.

**content_meta** (all 30 keys; used by the Sources screen, not by the sheet logic):
`schema_version=4`, `source_package=qurancomplex_tafsir_gharib_2026-08-14`,
`tafsir_title=التفسير الميسر للقرآن الكريم`, `tafsir_version=3.0`, `gharib_title=الميسر في غريب القرآن الكريم`,
`gharib_edition=الطبعة الثانية`, `publisher=مجمع الملك فهد لطباعة المصحف الشريف`,
`saadi_source_package=tafsircenter_saadi_2026-11-06`, `saadi_title=تيسير الكريم الرحمن في تفسير كلام المنان`,
`saadi_author=عبد الرحمن بن ناصر السعدي`, `saadi_source=مركز تفسير للدراسات القرآنية`, `saadi_source_url=https://tafsir.net`,
`saadi_license=CC BY 4.0`, `saadi_license_url=https://creativecommons.org/licenses/by/4.0/`,
`saadi_supplement_source=موسوعة القرآن الكريم — QuranEnc.com`, `saadi_supplement_version=1.0.0`,
`saadi_supplement_package=quranenc_saadi_2026-11-05`, `saadi_supplement_fetched_at=2026-11-05T15:18:08+00:00`,
`mukhtasar_source_package=tafsircenter_mukhtasar_2026-11-06`, `mukhtasar_title=المختصر في تفسير القرآن الكريم`,
`mukhtasar_source/…_url/…_license/…_license_url` (Tafsir Center, CC BY 4.0),
`nozool_source_package=tafsircenter_nozool_2026-11-08`, `nozool_title=أسباب النزول`, `nozool_source/…` (same).

#### tafsir_ayah — التفسير الميسر (Muyassar)
One row per ayah. `source_id` is an opaque upstream id (1..6236-ish, unused). `text_html` starts with the
ayah number in brackets and may contain `<span class='aya'>…</span>` (the only tag; 47 occurrences in 42
rows) around quoted Quran words. The source wraps quotes in U+FD61 (before) / U+FD60 (after):

```
1:1 | [1] أبتدئ قراءة القرآن باسم الله مستعيناً به، <span class='aya'>ﵡ ٱللَّهِﵠ</span> علم على الرب …
2:255 | [255] الله الذي لا يستحق الألوهية والعبودية إلا هو، الحيُّ الذي …
```

Processing (in this order, at load time):
1. `MuyassarText.normalize`: replace `ﵡ` (U+FD61) → `﴿` (U+FD3F) and `ﵠ` (U+FD60) → `﴾` (U+FD3E). Nothing else.
2. Display (`formatTafsirText`): regex `<span\s+class=['"]aya['"]>(.*?)</span>` (case-insensitive,
   dot-matches-newline); replace each match by group 1 styled **accent color + Bold**. Rest is plain.
   The `[n] ` prefix stays in the text.
3. Copy/share uses the same formatting's plain text (tags removed).

#### gharib_entry / gharib_ayah_map — معاني الكلمات (word meanings)
`word` = the Quran word/phrase in Uthmani; `meaning` = its gloss; `source_text` = `﴿word﴾: meaning`
(unused by the UI). `entry_index` = order inside the source ayah. 3 entries span two ayahs
(`ayah_end > ayah_start`, e.g. 42:1–2 «حمٓ عٓسٓقٓ», 53:19–20) — hence 11375 map rows; 5090 ayahs have ≥1 entry.

```
id|surah|ayah_start|ayah_end|entry_index|word|meaning
1|1|1|1|1|بِسۡمِ ٱللَّهِ|أبتدِئُ القراءةَ مُسْتعيناً باللهِ.
```

Query:
```sql
SELECT entry.* FROM gharib_entry AS entry
JOIN gharib_ayah_map AS ayah_map ON ayah_map.entry_id = entry.id
WHERE ayah_map.verse_key = ? ORDER BY ayah_map.sort_order ASC, entry.id ASC
```
This is the only "word meaning / alignment" data in the content DB; there is no per-word
Uthmani-index alignment for meanings (they are shown as a list of cards, see §4).

#### tafsir_passage + tafsir_ayah_group — Sa'di and Mukhtasar
Generic "passage-based tafsir": `row_id` = reading order within `source_id`; `group_id` = the passage shown
together on one screen; `tafsir_ayah_group` maps each ayah to the group that explains it.
Rows that only have a place in the order (title, lead-in) have `from_ayah = to_ayah = 0`.

- `source_id = 'saadi'`: 1736 groups. Kinds (Arabic, exact) and counts:
  `اسم السورة` 113, `مكان نزول السورة` 113, `البسملة` 86, `المقطع` 1742, `تفسير آية` 6067,
  `تكملة من الموسوعة` 4, `تمهيد للمقطع` 248, `خاتمة السورة` 90, `نجوم` 91.
- `source_id = 'mukhtasar'`: one row and one group per ayah, kind always `تفسير آية`, notes always empty.
  The text marks explained words with underscores `_word_` (4270 rows).

Sample (Sa'di, group 1 = Al-Fatiha):
```
row|group|surah|from|to|kind|text
1|1|1|0|0|اسم السورة|تفسير سورة الفاتحة
2|1|1|0|0|مكان نزول السورة|وهي مكية
3|1|1|1|7|المقطع|بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ (١) ٱلْحَمْدُ لِلَّهِ …
4|1|1|1|1|تفسير آية|{1} أي: أبتدئ بكل اسم لله تعالى؛ … {الله}: هو المألوه …
9|1|1|0|0|تمهيد للمقطع|ولهذا وجب على الإنسان أن يدعو الله به في كل ركعة …
```
Sa'di text conventions: Quran quotes and each explanation's leading ayah number are in braces `{…}`;
note anchors `⟦n⟧` (U+27E6 / U+27E7, n = 1-based within that row) in 220 rows; `notes` = one note per line
(non-blank lines, in anchor order). Paragraphs are separated by `\n`. Max row length 18 358 chars.
`المقطع` text is the Quran passage with ayah numbers `(١)`.

Lookup:
```sql
SELECT passage.* FROM tafsir_passage AS passage
WHERE passage.source_id = :src AND passage.group_id =
  (SELECT group_id FROM tafsir_ayah_group WHERE source_id = :src AND verse_key = :vk)
ORDER BY passage.row_id ASC
```
- Sa'di → all rows of the group → `TafsirPassage(rows, ayah)` (null if no rows).
- Mukhtasar → first row's `text` (raw, still with `_…_` marks).

Row kind mapping (`TafsirRowKind.fromSource`):

| Arabic `kind` | Kind |
|---|---|
| `اسم السورة` | SurahTitle |
| `مكان نزول السورة` | RevelationPlace |
| `البسملة` | Basmala |
| `المقطع` | QuranText |
| `تفسير آية`, `تكملة تفسير الآية` | AyahTafsir |
| `تكملة من الموسوعة` | Supplement |
| `نجوم` | Divider (text is `* * *`) |
| anything else (`تمهيد للمقطع`, `خاتمة السورة`, …) | Prose |

#### ayah_nozool — أسباب النزول
200 ayahs. `text` may contain `{…}` quotes and `⟦n⟧` anchors (193 rows); `notes` = hadith sources one per line.
Turned into a `TafsirPassageRow(kind: .prose, fromAyah: ayah, toAyah: ayah, text, notes)`.

### 2.2 `assets/databases/center_extras_v4.db` (7.9 MB)

Built by `tools/build_center_extras.py` from the Tafsir Center dataset (CC BY 4.0).

| table | rows |
|---|---|
| content_meta | 12 |
| page_fawaed | 2212 (604 pages, 2–6 per page) |
| surah_info | 114 |
| surah_section | 456 (4 per surah) |
| ayah_tajweed | 5838 (248 rows cover a run of ayahs) |
| surah_stats | 114 |
| root | 1720 |

```sql
CREATE TABLE content_meta (key TEXT NOT NULL, value TEXT NOT NULL, PRIMARY KEY(key));
CREATE TABLE page_fawaed (page INTEGER NOT NULL, position INTEGER NOT NULL, text TEXT NOT NULL, PRIMARY KEY(page, position));
CREATE TABLE surah_info (surah_number INTEGER NOT NULL, revelation_place TEXT NOT NULL, revelation_order INTEGER NOT NULL,
  surah_class TEXT NOT NULL, sajdah_ayahs TEXT NOT NULL, goal TEXT NOT NULL, PRIMARY KEY(surah_number));
CREATE TABLE surah_section (surah_number INTEGER NOT NULL, position INTEGER NOT NULL, title TEXT NOT NULL,
  text TEXT NOT NULL, notes TEXT NOT NULL, PRIMARY KEY(surah_number, position));
CREATE TABLE ayah_tajweed (surah_number INTEGER NOT NULL, from_ayah INTEGER NOT NULL, to_ayah INTEGER NOT NULL,
  text TEXT NOT NULL, PRIMARY KEY(surah_number, from_ayah));
CREATE TABLE surah_stats (surah_number INTEGER NOT NULL, begin_type TEXT NOT NULL, name_topic TEXT NOT NULL,
  word_count INTEGER NOT NULL, char_count INTEGER NOT NULL, repeated_ayahs TEXT NOT NULL,
  longest_words TEXT NOT NULL, missing_letters TEXT NOT NULL, PRIMARY KEY(surah_number));
CREATE TABLE root (id INTEGER NOT NULL, root TEXT NOT NULL, word_count INTEGER NOT NULL, ayah_count INTEGER NOT NULL,
  forms TEXT NOT NULL, occurrences TEXT NOT NULL, PRIMARY KEY(id));
```

content_meta: `schema_version=4`, `source_package=tafsircenter_full_2026-11-12`, `source=مركز تفسير للدراسات القرآنية`,
`source_url=https://tafsir.net`, `dataset_url=https://huggingface.co/datasets/tafsircenter/tafsir-mcp-data`,
`license=CC BY 4.0`, `license_url=…/by/4.0/`, plus `fawaed_rows_sha256`, `surah_rows_sha256`,
`tajweed_rows_sha256`, `stats_rows_sha256`, `roots_rows_sha256` (build checks only).

Meaning and samples:

- **page_fawaed** — «فوائد الصفحة», lessons the Mukhtasar draws from each mushaf page (1..604), ordered by
  `position`. May contain Quran quotes in `﴿…﴾` (15 rows). `SELECT text FROM page_fawaed WHERE page=? ORDER BY position`.
  `1|1|افتتح الله تعالى كتابه بالبسملة؛ ليرشد عباده أن يبدؤوا أعمالهم وأقوالهم بها طلبًا لعونه وتوفيقه.`
- **surah_info** — `revelation_place` ∈ {`مكية`,`مدنية`}; `revelation_order` int; `surah_class` ∈
  {`المثاني`,`الطوال`,`المئين`,`طوال المفصل`,`أوساط المفصل`,`قصار المفصل`}; `sajdah_ayahs` comma list
  (e.g. 22 → `18,77`, empty for none); `goal` one sentence.
  `1|مكية|5|المثاني||تحقيق العبودية الخالصة لله تعالى.`
- **surah_section** — 4 per surah, positions 1..4 with titles exactly `أسماء السورة`, `نزول السورة`,
  `فضائل السورة`, `عدد آياتها`. `text` lines may be: a sub-heading = whole line `*…*`; a starred point =
  line starting `* ` (not `**`); a divider `* * *`; `{…}` quotes; `⟦n⟧` anchors. `notes` one per line.
- **ayah_tajweed** — one note per ayah or per run (`from_ayah..to_ayah`); Quran words in braces; one paragraph
  per line; list items start with `•`. Lookup:
  `SELECT * FROM ayah_tajweed WHERE surah_number=? AND from_ayah<=? AND to_ayah>=? LIMIT 1`.
  `1|2|2|{الْحَمْدُ} {الْعَالَمِينَ}: لام (أل) فيهما قمرية ساكنة مظهرة. ويحترز من فتح الدال.\nولام اسم الجلالة …`
- **surah_stats** — `begin_type` ∈ {`ثناء`,`حروف مقطعة`,`نداء`,`خبر`,`قسم`,`شرط`,`أمر`,`استفهام`,`دعاء`,`تعليل`};
  `name_topic` (may be empty); `word_count`, `char_count`; `repeated_ayahs` comma list; `longest_words` one
  per line (vocalised); `missing_letters` letters run together.
  `1|ثناء|القرآن|29|139||الْمُسْتَقِيمَ|ثجخزشظف` / `2|حروف مقطعة|حيوانات|6117|25886|47,122,134,141|فَلْيَسْتَجِيبُوا|`
- **root** — see §6.4. `forms` = lines `form\tcount`, most frequent first; `occurrences` = space-separated
  `ayahKey:word:form` with ayahKey = surah×1000+ayah, `word` = 0-based index among the ayah's Uthmani
  words (waqf-sign tokens excluded; see §6.2), `form` = 0-based index into `forms`.
  ```
  556|رحم|339|313|رحيم\t95\nرحمة\t79\nالرحمن\t57\n…|1001:2:2 1001:3:0 1003:0:2 …
  ```
  Index query (no occurrences): `SELECT id, root, word_count, ayah_count, forms FROM root ORDER BY id`;
  occurrences on demand: `SELECT occurrences FROM root WHERE id=? LIMIT 1`.

---

## 3. Model objects (port 1:1)

```swift
enum TafsirRowKind { surahTitle, revelationPlace, basmala, quranText, ayahTafsir, supplement, divider, prose }
struct TafsirPassageRow { kind; fromAyah: Int; toAyah: Int; text: String; notes: [String] }
  covers(ayah) = fromAyah in 1...ayah && ayah <= toAyah       // 0-range rows never cover
  plainText = text.replacing(/⟦(\d+)⟧/, "").trimmed
  static parseNotes(col) = col.split by lines, drop blank lines
struct TafsirPassage { rows; ayah
  focusRows = indices where (kind == .ayahTafsir || kind == .supplement) && covers(ayah)
  hasOwnTafsir = !focusRows.isEmpty
  focusIndex = focusRows.first ?? (first index where kind == .quranText && covers(ayah)) ?? 0
  shareRows = hasOwnTafsir ? focusRows.map{rows[$0]} : rows.filter{ kind ∈ {.ayahTafsir,.supplement,.prose} }
  shareText = shareRows.map(\.plainText).joined("\n\n")
  sharesSupplement = shareRows.contains{ $0.kind == .supplement } }
struct AyahExplanation { tafsirHtml: String?  // Muyassar, already bracket-normalized
  meanings: [GharibMeaning(word, meaning, sourceText)]; saadi: TafsirPassage?; mukhtasar: String?; nozool: TafsirPassageRow? }
```

`MukhtasarText`: `Gloss = /_([^_\n]+)_/`; `plain(raw) = raw.replacing(Gloss, "$1")`.
`SharedText.limit(text, max = 30_000)`: if longer, take first `max` chars, cut at last `' '` or `'\n'` if that
index > max/2, `trimEnd`, append `" … (مقتطع)"`.

Surah card (`SurahCard`): revelationPlace, revelationOrder, surahClass, sajdahAyahs `[Int]`, goal,
sections `[SurahCardSection(title, row: TafsirPassageRow(.prose,0,0,text,notes))]` = the 4 `surah_section`
rows + a fifth «إحصاءات» section built from `surah_stats` (if present); beginType (blank→nil), wordCount.
`TajweedNote(fromAyah, toAyah, text)`.

---

## 4. The explanation sheet (التفسير)

Entry: long-press an ayah → action card → «التفسير». Also «فوائد الصفحة» (header/More menu) and the index's
ⓘ button open standalone sheets (§5).

### 4.1 Sources

Source ids (persisted strings):

| id | menu label (`menuLabel`) | share title | credit |
|---|---|---|---|
| `saadi` | تفسير السعدي | تفسير السعدي | SAADI_CREDIT |
| `mukhtasar` | المختصر في التفسير | المختصر في تفسير القرآن الكريم | MUKHTASAR_CREDIT |
| `muyassar` | التفسير الميسر | التفسير الميسر | MUYASSAR_CREDIT |
| `meanings` | معاني الكلمات | معاني الكلمات | GHARIB_CREDIT |
| `tajweed` | التجويد | أحكام التجويد | TAJWEED_CREDIT |
| `page_fawaed` | فوائد الصفحة | فوائد الصفحة | FAWAED_CREDIT |
| `surah_card` | عن السورة | عن السورة | SURAH_CARD_CREDIT |
| `pack:<id>` | pack `title` | pack `title` | pack `credit` (from pack_meta) |

- `BUILT_IN` order (menu order) = saadi, mukhtasar, muyassar, meanings, tajweed, page_fawaed, surah_card.
- `DEFAULT_PINNED` = saadi, mukhtasar, muyassar, meanings. `MAX_PINNED = 4`.
- Unknown source → Saadi tab. `isAvailable(s)`: pack → installed; else `s ∈ BUILT_IN`.
- `opening(last)` = last if available else `saadi`.
- `parsePinned(raw)`: nil → defaults; else split `,`, trim, keep BUILT_IN or `pack:` with non-blank id,
  distinct, take 4. `encodePinned` = join `,`.
- `togglePin(pinned, s)`: if pinned → remove; if 4 already → nil (UI toast
  «يمكن تثبيت ٤ مصادر على الأكثر؛ ألغِ تثبيت أحدها أولًا.»); else append. The controller first drops pins on
  deleted packs (`visiblePinned`) before toggling.
- Legacy migration (only if no stored source): old `preferred_tafsir` in {saadi,mukhtasar,muyassar} → it;
  `"more"` + non-blank `preferred_pack` → `pack:<pack>`; else saadi.
- Persisted (device-local): `explanation_source` (string), `pinned_sources` (comma string),
  `explanation_text_scale` (int).
- Text scale steps (% of reading size): `[60, 70, 85, 100, 115, 130, 150, 175]`, default 100; stored value
  normalized to nearest step; step ±1 clamped. Applied by multiplying fontSize and lineHeight.
- Pack order everywhere: `PACK_ORDER = ["ibn_kathir","tabari","baghawi","qurtubi","shawkani","ibn_ashur","irab"]`,
  unknown ids last.

Credits (exact strings; `LICENSED` =
`من قاعدة بيانات مركز تفسير للدراسات القرآنية (https://tafsir.net)، برخصة المشاع الإبداعي CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/)`):
- SAADI: `المصدر: تفسير السعدي، {LICENSED}، مع تعديلات في العرض وتصحيحات يسيرة.`
- SUPPLEMENT (appended with a space when a Sa'di share includes a Supplement row):
  `وفيه تكملة من موسوعة القرآن الكريم (QuranEnc.com، الإصدار 1.0.0).`
- MUKHTASAR: `المصدر: المختصر في تفسير القرآن الكريم، {LICENSED}، مع إبراز الكلمات المفسَّرة وإصلاح علامات يسيرة.`
- FAWAED: `المصدر: فوائد «المختصر في تفسير القرآن الكريم»، {LICENSED}.`
- SURAH_CARD: `المصدر: {LICENSED}.`
- TAJWEED: `المصدر: أحكام التجويد، {LICENSED}، مع إصلاح يسير في التنسيق.`
- MUYASSAR: `المصدر: التفسير الميسر، الإصدار 3.0 — مجمع الملك فهد لطباعة المصحف الشريف.`
- GHARIB: `المصدر: الميسر في غريب القرآن الكريم، الطبعة الثانية — مجمع الملك فهد لطباعة المصحف الشريف.`

### 4.2 Loading
On open / ayah change: cancel previous job, state = loading, load `AyahExplanation` (Muyassar row, meanings,
Sa'di passage, Mukhtasar text, nozool) in one go. Error → «تعذر فتح المحتوى. حاول مرة أخرى.» + button
«إعادة المحاولة». Independently (keyed by page/surah/verseKey): page fawaed, surah card, tajweed note.
Pack text is loaded only for the pack page currently selected (one at a time; newer request cancels older).

### 4.3 Layout (bottom sheet, 92% height, fully expanded)
1. **Header row**: «{surahNameAr} • الآية {n}» (17sp ExtraBold, 1 line) + sajdah badge if `isSajdah`;
   below: «صفحة {page} • الجزء {juz}» (bodySmall, muted). Right side: text tools (font size popover with
   decrease / «{scale}٪» / increase, disabled at ends; Copy «نسخ {title}»; Share «مشاركة {title}»; both
   disabled when no share text), then close ✕ («إغلاق»).
2. **Source bar** (rounded 16, surfaceVariant 60%): ‹ prev arrow («المصدر السابق») | centered tappable
   title (`titleOf(page)`: built-in menuLabel / pack title, fallback «المصادر») with ▾ and, if >1 page, page
   dots (current 16×6 accent capsule, others 6×6 at 30%) | › next arrow («المصدر التالي»). Arrows shown only if
   count > 1, dimmed at ends. Tapping the title opens the **sources menu**:
   - caption «ثبّت بالدبوس ما تريد التنقّل بينه بالسحب»
   - every BUILT_IN source (check mark when current, bold accent label when current, trailing pin
     toggle filled/outlined with a11y «تثبيت X» / «إلغاء تثبيت X»)
   - divider + installed packs (same row type), if any
   - divider + «تنزيل تفاسير أخرى» (download icon) → opens Tafsir Library (§7).
3. **Nozool bar** (only when the ayah has a nozool row, not loading, and the current tab is not
   page_fawaed / surah_card): collapsed row «سبب النزول» + chevron; expanded shows paragraphs (split `\n`)
   formatted like Sa'di, inside a scroll capped at 40% screen height, + the notes toggle.
4. **Pager**: pages = visible pinned sources; if the current source is not pinned it is appended as a last
   page. Horizontal swipe changes the source once the pager settles (only for user drags); choosing from the
   menu or arrows animates the pager. The pager is re-created per verseKey so a new ayah starts scrolled to top.
5. **Ayah step bar** (bottom, divider above): start side «السابقة» / end side «التالية», each with a caption
   and the place: «الآية {n}» if same surah, else «{surahNameAr} {n}». Hidden at mushaf ends. Going to another
   ayah keeps the current source (and the reader page turns behind the sheet).

### 4.4 Page contents per source
Common: lists use 20pt padding; the last item is always a `SourcesLink` («المصادر والتراخيص» with ⓘ) that
opens the Sources & Licenses dialog. Accent = theme primary. Empty message centered, 28pt vertical padding.

- **Saadi** — whole passage, one list item per row; if `!hasOwnTafsir` a lead item (muted):
  «لم يُفرد السعدي هذه الآية بتفسير مستقل، وهذا تفسير المقطع الذي تقع فيه.»; on load scroll to
  `focusIndex (+1 if lead item)` when hasOwnTafsir. Row rendering:
  - SurahTitle: centered, titleMedium ExtraBold accent.
  - RevelationPlace: centered labelLarge muted (Sa'di formatting) + its notes.
  - Basmala: centered, reading style, accent.
  - Divider: centered muted text.
  - QuranText: rounded-16 card (surfaceVariant 55%), 16pt padding, reading style, accent text.
  - AyahTafsir / Prose / Supplement: Sa'di-formatted text + notes; Supplement is preceded by
    «تكملة من موسوعة القرآن الكريم، غير موجودة في نسخة مركز تفسير:» (labelMedium muted). A **focused** row
    (index ∈ focusRows) sits in a rounded-16 box: fill accent 7%, 1pt border accent 30%, 14pt padding.
  - Empty passage: «لا يتوفر تفسير لهذه الآية.»
- **Sa'di formatting** (`formatSaadiText`, also used for packs, nozool, tajweed, surah sections): regex
  `\{[^{}\n]*\}|⟦(\d+)⟧`. Brace spans (braces kept) → accent SemiBold. Anchor `⟦n⟧` → superscript
  «(n)» in Arabic digits, accent, 0.7em. Plain otherwise.
- **Notes toggle** (`SaadiNotes`, any row with notes): text button «حواشي المحقق ({count})» + chevron
  (a11y «إظهار الحواشي» / «طيّ الحواشي»), collapsed by default; expanded lists «({i}) {note}» bodySmall muted.
- **Mukhtasar** — single text; `_x_` → x in accent SemiBold. Empty: «لا يتوفر تفسير لهذه الآية.»
- **Muyassar** — single text via `formatTafsirText`. Empty: same message.
- **Meanings** — list (16pt padding, 10pt spacing) of rounded-16 cards (surfaceVariant 55%, 16pt padding):
  `word` (titleMedium ExtraBold accent) then `meaning` (bodyMedium, 5pt top). Empty:
  «لا توجد كلمات غريبة مسجّلة لهذه الآية.»
- **Tajweed** — spinner until loaded; null → «لا ملاحظات تجويد لهذه الآية.»; if the note covers a run:
  lead «ملاحظة واحدة على {الآيات a–b}»; paragraphs (split `\n`, non-blank) Sa'di-formatted, a paragraph
  starting with `•` indented 8pt.
- **Page fawaed** — lead «ما يُستفاد من آيات الصفحة، من «المختصر في التفسير»»; each faidah with a 7pt accent
  dot; `﴿…﴾` spans → accent SemiBold. Empty: «لا فوائد مسجّلة لهذه الصفحة.»
- **Surah card** — see §5.
- **Pack** — if pack was deleted: «هذا الكتاب لم يعد منزَّلًا على الجهاز.\nيمكنك تنزيله من جديد من مكتبة
  التفاسير، أو اختيار مصدر آخر من قائمة «المصادر».» + button «مكتبة التفاسير». Otherwise spinner → content:
  rows split into paragraphs (each its own list item — rows can be book length); before the first paragraph
  of a row with `toAyah > fromAyah && fromAyah > 0`: «تفسير الآيات ({from}–{to})» (labelLarge muted);
  paragraphs Sa'di-formatted; notes toggle after a row's last paragraph. If `!hasOwnTafsir`: lead
  «لم يُفرد {author|title} هذه الآية بتفسير مستقل، وهذا تفسير الموضع الذي تقع فيه.». If multi-row and
  hasOwnTafsir, scroll to the first paragraph of focusIndex. No row: «لا يتوفر نص لهذه الآية في هذا الكتاب.»
  I'rab packs (`ayah_text`) are shown as a one-row passage with kind AyahTafsir.

### 4.5 Copy / share text
Built for the selected tab when state is loaded:
- content: Muyassar = formatted plain text; Saadi = `passage.shareText`; Mukhtasar = `MukhtasarText.plain`;
  Meanings = entries `"{word}: {meaning}"` joined `"\n\n"`; Pack = passage.shareText or row.plainText.
- Generic envelope (if content non-blank):
  ```
  {shareTitle}
  سورة {surahNameAr} • الآية {n}

  {SharedText.limit(content)}

  {credit}
  ```
  (credit = tab credit [+ " " + SUPPLEMENT_CREDIT for Sa'di with supplement] or pack credit).
- Tajweed: `"أحكام التجويد\nسورة {name} • {الآية n | الآيات a–b}\n\n{text}\n\n{TAJWEED_CREDIT}"`.
- Fawaed: `"فوائد الصفحة {page}\n\n" + fawaed.map{"• "+$0}.joined("\n") + "\n\n{FAWAED_CREDIT}"` (nil if empty).
- Surah card: `"عن سورة {name}\n\n{card.summary(name, ayahCount)}\n\n{SURAH_CARD_CREDIT}"`.
Copy puts plain text on the clipboard (label = title); Share = system share sheet with subject = title.

---

## 5. Surah info («عن السورة») and page fawaed sheets

Standalone sheet frame (same header style): title, subtitle, text tools, close.
- Page fawaed sheet: title «فوائد الصفحة {page}», subtitle «سورة {name}» or «المختصر في التفسير»,
  share title «فوائد الصفحة».
- Surah card sheet (from index ⓘ): title «سورة {name}», subtitle «السورة {n} • تبدأ في الصفحة {firstPage}»,
  share title «عن سورة {name}», plus a «الانتقال إلى السورة» button at the end of the card.

Surah card content: spinner while loading; failed → «تعذّر فتح بطاقة السورة.»
1. Fact chips (flow layout, pill, 12×6 padding): revelationPlace (emphasized: accent 14% fill, accent SemiBold),
   `ayahs(count)`, `words(wordCount)` if stats, «تبدأ ب{beginType}» if stats, «ترتيبها في النزول {order}»,
   «من {surahClass}», and if sajdah «سجدة: {sajdahPlaces}».
2. Goal box (primaryContainer 45%): «مقصد السورة» (labelLarge accent SemiBold) + goal.
3. Each section: collapsible header (title in accent SemiBold + chevron; a11y «إظهار X» / «طيّ X»), all
   collapsed initially. Open body: one item per non-blank line: sub-heading `^\*([^*\n]+)\*$` → titleSmall Bold
   accent; divider `^\*(?:\s*\*)+$` → centered «⁂»; starred `^\*\s+(?!\*)(.+)$` → bold, Sa'di-formatted group 1;
   else Sa'di-formatted bodyMedium. Then notes toggle.

Arabic count helpers (exact):
- `ayahs(n)`: 1 «آية واحدة», 2 «آيتان», n%100∈3…10 «{n} آيات», else «{n} آية».
- `words(n)`: 1 «كلمة واحدة», 2 «كلمتان», n%100∈3…10 «{n} كلمات», else «{n} كلمة».
- `sajdahPlaces(list)` = list.map{«الآية {n}»}.joined(«، و») → «الآية ١٨، والآية ٧٧».
- Stats section lines (title «إحصاءات», each a line, missing facts skipped):
  `• عدد حروفها: {char}، وعدد كلماتها: {word}.` /
  `• موضوع اسمها: {name_topic}.` / `• آيات يتكرر نصها فيها: {a، b}.` /
  `• أطول كلماتها: {w1}، {w2}.` (each word wrapped in braces `{w}` so it renders as a quote) /
  `• حروف هجاء لم ترد فيها: {letters separated by spaces}.`
- `summary(name, ayahCount)` = `سورة {name}: {place}، {ayahs(count)}، ترتيبها في النزول {order}، ومن {class}.`
  + (if sajdah) `\nفيها سجدة تلاوة: {sajdahPlaces}.` + `\nمقصدها: {goal}`.

Ayah counts per surah come from `SurahAyahCounts` (standard 114-entry table; another spec).

---

## 6. Search (البحث) — exact algorithm

Files: `data/ArabicText.kt`, `data/AyahSearchIndex.kt`, `data/ArabicStemmer.kt`, `data/WordAlignment.kt`,
`data/RootSearch.kt`, `reader/SearchScreen.kt`, `reader/SearchSession.kt`, `reader/ReaderViewModel.kt`.
All pure logic — port verbatim and port the unit tests (`app/src/test/.../data/*Search*`, `ArabicTextTest`,
`ArabicStemmerTest`, `WordAlignmentTest`, `RootSearchTest`).

### 6.1 Folding: `normalizeArabic(s)`
Per UTF‑16 char, in this priority:

| input | output |
|---|---|
| U+064B…U+0655 (fathatan, dammatan, kasratan, fatha, damma, kasra, shadda, sukun, maddah-above, hamza-above, hamza-below) | removed |
| U+06D6…U+06ED (Quranic annotation block: waqf signs, small high letters, ۞ U+06DE, ۩ U+06E9, small waw U+06E5, small yeh U+06E6, U+06DF small high rounded zero, …) | removed |
| U+0670 superscript (dagger) alef `ٰ` | removed |
| U+0640 tatweel `ـ` | removed |
| `أ` U+0623, `إ` U+0625, `آ` U+0622, `ٱ` U+0671 | `ا` U+0627 |
| `ى` U+0649, `ئ` U+0626 | `ي` U+064A |
| `ؤ` U+0624 | `و` U+0648 |
| `ة` U+0629 | `ه` U+0647 |
| anything else (incl. `ء` U+0621, spaces, digits, Latin) | unchanged |

No lowercasing, no other whitespace handling. Hamza `ء` is kept.

`foldWords(s)` = `normalizeArabic(s).split(" ")` dropping empty pieces; `foldPhrase(s)` = joined by one space.

### 6.2 Index build (once, off main thread, first search after ayah data loaded)
For each marker in mushaf order:
- Surah list: first marker of each surah → `Surah(number, nameAr, folded: foldPhrase(nameAr), firstPage: marker.page)`.
- **Uthmani words**: tokenize `textUthmani` on `' '` keeping empty tokens (start..end exclusive, UTF‑16);
  fold each token with `normalizeArabic`; keep only non-empty folded tokens (this drops standalone waqf
  signs and the leading-space empty token). Record `uthmaniSpans = [start0,end0,start1,end1,…]` (offsets
  into the **original** `textUthmani`) and `uthmaniWords`.
  `uthmani = FoldedWords(uthmaniWords.joined(" "))`.
- **Imlaa'i**: `imlaeiWords = foldWords(textImlaei)`; `imlaei = FoldedWords(joined " ")`.
- **Stemmed**: `stemmed = FoldedWords(lightStemArabic(imlaei.text))` (word i of stemmed ≡ imlaa'i word i).
- `imlaeiToUthmani = alignWords(imlaeiWords, uthmaniWords)` (nil for 72:16 only).

`FoldedWords(text)`: words separated by exactly one space; `starts` = [0] + (i+1 for every space at i);
`wordAt(offset)` = binary search largest start ≤ offset; `wordEnd(w)` = `starts[w+1]-1` or `text.count`.

`forEachMatch(q)`: for every occurrence of `q` (search from 0, next search from `start+1`, so overlapping
occurrences count): `first = wordAt(start)`, `last = wordAt(end-1)`;
`whole = text[starts[first]..<start] ∈ WORD_PREFIXES && text[end..<wordEnd(last)] ∈ WORD_ENDINGS`.

```
WORD_PREFIXES = { "", "و","ف","ب","ك","ل","س",
                  "ال","وال","فال","بال","كال","لل","ولل","فلل",
                  "وب","فب","ول","فل","وك","فك","وس","فس" }
SINGLE_ENDINGS = ["ه","ها","هم","هما","هن","ك","كم","كما","كن","نا","ني","ي",
                  "ون","ين","ان","ات","وا","ت","تم","تن","تما","ا"]
WORD_ENDINGS = {""} ∪ SINGLE_ENDINGS ∪ { a+b | a,b ∈ SINGLE_ENDINGS }
```
(Interrogative أ deliberately not a prefix.)

### 6.3 `search(query, limit = ∞)`
1. `raw = query.trimmed` (Kotlin `trim()` = strips chars ≤ U+0020); empty or limit ≤ 0 → empty results.
2. **Verse key**: regex `^\s*(\d{1,3})\s*[:：]\s*(\d{1,3})\s*$` (ASCII digits only; colon may be `:` or
   fullwidth `：` U+FF1A). Key = `"\(Int-string g1):\(g2)"` — note it uses the captured strings verbatim,
   so `"02:255"` → `"02:255"` does not match any verseKey and falls through. If an entry with that verseKey
   exists → return `[Hit(marker, .verse, highlights: [])]`, no surahs. Otherwise fall through to text search
   (e.g. `2:1000` → normal fruitless scan).
3. `q = foldPhrase(raw)`; empty → empty.
4. **Surah hits**: every surah whose `folded` name `contains(q)` (substring) → `SurahHit(number, nameAr, firstPage)`
   in surah order. Surah hits do **not** suppress ayah hits; the ayahs listed are only those whose text has q.
5. **Exact pass** over entries in mushaf order:
   - `inImlaei = imlaei.text.contains(q)`, `inUthmani = uthmani.text.contains(q)`; neither → skip.
   - mark `reached[i]`.
   - `Marks(wordCount = uthmani word count)` with `whole[]`, `part[]`, `anyWhole`.
   - if inImlaei: for each imlaa'i match (first,last,whole) → `addImlaei`: if alignment nil or
     `2*last+1 >= map.count` → only `if whole { anyWhole = true }`; else
     `add(map[2*first], map[2*last+1], whole)`.
   - if inUthmani: for each Uthmani match → `add(first, last, whole)`.
   - `add(f,l,isWhole)`: `if isWhole {anyWhole = true}`; set `(isWhole ? whole : part)[f...l] = true` (in range only).
   - `anyWhole` → WORD tier with highlights `spansOf(whole)`; else PARTIAL with `spansOf(part)`.
6. **Stemmed pass** ("نتائج قريبة"): `sq = lightStemArabic(q)`; if non-empty and `word.count + partial.count < limit`:
   for entries not reached where `stemmed.text.contains(sq)`: marks via `addImlaei(first,last,isWhole:false)`
   for every stemmed match → STEMMED hit with `spansOf(part)`.
7. Result ayahs = WORD (mushaf order) + PARTIAL + STEMMED, truncated to `limit`. Results = (surahHits, ayahs).

`spansOf(marked)`: runs of consecutive marked Uthmani words → one range
`uthmaniSpans[2*w] ..< uthmaniSpans[2*last+1]` (covers inner spaces, so a phrase is one stretch).

`hitsAt(words: [verseKey: Set<wordIndex>], tier = .root)`: entries in mushaf order whose key is in the map;
mark indices within range; `Hit(marker, tier, spansOf(marked))`.

### 6.4 Light stemmer: `lightStemArabic(text)`
Split on `' '`, skip empty words, stem each, join with single spaces (so it also collapses double spaces).
```
SUFFIXES (longest first) = ["هما","كما","هم","هن","كم","كن","نا","ها","ون","ين","ات","ان","وا","ه","ي"]
ARTICLE_PREFIXES = ["وال","فال","بال","كال","لل","ال"]
PARTICLE_PREFIXES = ["و","ف","ب","ك","ل"]
MIN_STEM = 4, MIN_STEM_AFTER_ARTICLE = 3
stemWord(w):
  for s in SUFFIXES: if w.hasSuffix(s) { if w.count - s.count >= 4 { w = drop s }; break }   // first matching suffix only
  for p in ARTICLE_PREFIXES: if w.hasPrefix(p) { return (w.count - p.count >= 3) ? drop p : w }
  for p in PARTICLE_PREFIXES: if w.hasPrefix(p) { return (w.count - p.count >= 4) ? drop p : w }
  return w
```
Counts are in UTF-16 units (= letters, after folding). Pinned examples: صابرين/والصابرين/بالصابرين/الصابرون
→ «صابر»; كتابهم → «كتاب»; «الذين امنوا» → «ذين امنوا»; «رب  العلوم» → «رب علوم»; المقربون ≡ المقربين.

### 6.5 Word alignment: `alignWords(imlaei, uthmani) -> [Int]?`
`skeleton(w)` = w with `ا و ي ء` removed. `si`, `su` skeleton arrays; n, m sizes; `map = [Int](2n)`.
```
nextAgrees(a,b) = (a >= n || b >= m) ? (a >= n && b >= m) : si[a] == su[b]
a = 0, b = 0
while a < n && b < m:
  if si[a] == su[b] { pair(a,b,b); a+=1; b+=1; continue }
  extra = (n-a) - (m-b)
  for k in 2...3:  // several imlaa'i → one uthmani (يا قوم → يقوم)
    if a+k > n || concat(si,a,k) != su[b] { continue }
    if extra < k-1 && !nextAgrees(a+k, b+1) { continue }
    for t in 0..<k { pair(a+t, b, b) }; a += k; b += 1; continue outer
  for k in 2...3:  // one imlaa'i → several uthmani (بعدما → بعد ما)
    if b+k > m || si[a] != concat(su,b,k) { continue }
    if -extra < k-1 && !nextAgrees(a+1, b+k) { continue }
    pair(a, b, b+k-1); a += 1; b += k; continue outer
  pair(a,b,b); a+=1; b+=1      // plain spelling difference
return (a == n && b == m) ? map : nil
```
`pair(a, first, last)`: `map[2a] = first; map[2a+1] = last`. Expected on the corpus: nil only for 72:16.

### 6.6 Root search (`RootSearch`)
- Load all roots once (`rootIndex()` rows) → `Root(id, root, wordCount, ayahCount, forms: parseForms)`.
- `parseForms`: each line, tab index must be > 0, count = Int after tab; else line skipped.
- `parseOccurrences`: split `' '`; each item split `':'` must have 3 ints → `Occurrence(surah: key/1000,
  ayah: key%1000, word, form)`.
- `Index`: `byRoot[normalizeArabic(root)]` → [Root]; `byForm[normalizeArabic(form.text).removing(" ")]` →
  [Root] (no duplicate root per form key).
- `match(query)`: `q = normalizeArabic(query.trimmed)`; if `q.count < 2` or q contains `' '` → `[]`.
  `found` = ordered set:
  1. `byRoot[q]` sorted by wordCount desc;
  2. then `byForm[q]` sorted by wordCount desc;
  3. if still empty: for prefix in `["وال","فال","بال","كال","ولل","فلل","لل","ال","و","ف","ب","ك","ل"]`
     (this order): skip unless `q.hasPrefix(p) && q.count - p.count >= 2`; `rest = q.dropFirst(p)`;
     add `byForm[rest]`; if `p.hasSuffix("لل")` also add `byForm["ال" + rest]`; stop at first prefix that
     found something. Then return `found.sorted(by wordCount desc).prefix(3)`.
  Otherwise return `found.prefix(3)` (MAX_SUGGESTIONS = 3; root-match group before form-match group).
  Examples: «رحم», «الرَّحْمَٰن», «رحمة», «رحمه», «ورحمة» → رحم; «وكتاب», «للكتاب» → كتب; «ملك» → [ملك, ألك].
- Root results: for the chosen root (and optional form index), parse occurrences, build
  `[verseKey: Set<word>]` (filter `o.form == form` if a form is chosen), then `index.hitsAt(words)` (tier ROOT).
- Coverage blurb (docs): ١٧٢٠ roots, ~51k words incl. proper names, excluding particles/pronouns.

### 6.7 What the ViewModel returns
`SearchResults(surahs, ayahs: [SearchResult(verseKey, surahNameAr, ayahNumber, page, text: textUthmani,
tier, highlights)], roots: rootIndex.match(query))`. `isEmpty` = all three empty.
`RootResults(root, form, ayahs)`.

### 6.8 Search screen UI
- Top bar «البحث»; text field placeholder «ابحث عن آية أو سورة», clear ✕ («مسح البحث») resets the session,
  IME action Search hides keyboard. Opens with keyboard only if the query is empty.
- `MinQueryLength = 2` (on trimmed query), debounce `220 ms` (new keystroke cancels). An already-answered
  query is not re-run. After results arrive scroll list to top.
- States: empty → «اكتب كلمة للبحث في نص المصحف أو اسم السورة»; 1 char → «اكتب حرفين على الأقل»;
  searching → spinner; no results → «لا توجد نتائج».
- Rows, in order:
  1. If roots: header «البحث بالجذر» (note «كل الكلمات المشتقة من الجذر، بكل صيغها»), then root rows:
     title «جذر «{root}»», meta `placesLabel(wordCount)`, supporting
     «في {ayahsLabel(ayahCount)} • منه: {first 4 forms joined «، »}». Tap → root view.
  2. If surahs: header «السور» with count `surahsLabel(n)`; rows «سورة {name}», meta «صفحة {firstPage}»;
     tap jumps to that page.
  3. Ayahs, a header each time the tier changes (count = number in that tier):
     WORD → «الكلمة نفسها» (or «العبارة نفسها» when the query contains a space);
     PARTIAL → «ضمن كلمات أخرى», note «الحروف التي كتبتها جزء من كلمة مختلفة»;
     STEMMED → «نتائج قريبة», note «مشتقة من الكلمة نفسها، وقد لا تطابق ما تبحث عنه تمامًا»;
     VERSE / ROOT → no header.
     Ayah row: title «{surahNameAr} • آية {n}», meta «صفحة {page}», supporting text = marked snippet
     (two lines, reading font), selected-state if it was the last opened row.
- Marked snippet: body = text.trimEnd; begin = first non-space; if there are > `MaxWordsBeforeMark = 6`
  word starts before the first highlight, begin = start of the word `LeadWords = 3` before it, and prefix
  «… ». Highlight style: accent text + accent 14% background.
- Count labels: `ayahsLabel` 1 «آية واحدة», 2 «آيتان», 3…10 «{n} آيات», else «{n} آية» (note: n in 3..10,
  not n%100); `surahsLabel` 1 «سورة واحدة», 2 «سورتان», 3…10 «{n} سور», else «{n} سورة»;
  `placesLabel` 1 «موضع واحد», 2 «موضعان», n%100∈3…10 «{n} مواضع», else «{n} موضعًا»;
  `formsLabel` 1 «صيغة واحدة», 2 «صيغتين», n%100∈3…10 «{n} صيغ», else «{n} صيغة».
- **Root view**: top bar «جذر «{root}»» (Back returns to results); line
  «{placesLabel(wordCount)} في {ayahsLabel(ayahCount)}، على {formsLabel(forms.count)}»; horizontal chips
  «الكل» + one per form «{text} ({count})» (tapping a selected chip deselects); count line
  `ayahsLabel(results.count)`; list of ayah rows (same row view).
- **Opening a result**: jump to its page and flash the ayah: orange `#F4511E` at alpha 0.32×level over the
  ayah's rects (corner 8): animate 0→1 (260ms), 1→0.3 (320ms) twice, →1 (260ms), hold 5000ms, fade →0 (900ms).
- **Session** (kept while the app runs, not across launches): query, answer(query, results), openRoot,
  rootForm, rootResults, list scroll states, openedKey (`"ayah:<vk>"`, `"surah:<n>"`, `"root-ayah:<vk>"`),
  returnPage. A floating chip «نتائج البحث: «{query}»» (secondaryContainer, max width 220, ✕ «إخفاء») shows
  over the page a result opened, reopening the search as left; it disappears when the reader goes more than
  `SearchReturnReach = 2` pages away or dismisses it.

### 6.9 Reference values (computed by a faithful Python port of 6.1–6.4 over `ayah_regions.json`; re-verify against Android tests)
| query | surahs | WORD | PARTIAL | STEMMED | first keys |
|---|---|---|---|---|---|
| رب | – | 871 | 201 | 0 | 1:2, 2:5, 2:21 |
| الملائكة | – | 53 | 0 | 20 | 2:31, 2:161 |
| المقربين | – | 4 | 0 | 5 | 3:45, 7:114, 26:42, 56:88, then 4:172… |
| مريم | [19] | 31 | 0 | 0 | 2:87, 2:253, 3:36 |
| الله | – | 1731 | 15 | 0 | 1:1, 2:7 |
| داود | – | 15 | 1 | 0 | 2:251 |
| أولئك | – | 187 | 2 | 0 | 2:5 |
| الحي القيوم | – | 2 | 0 | 0 | 2:255, 3:2 |
| يا قوم | – | 49 | 0 | 0 | 2:54 |
| الرحمن | [55] | 48 | 0 | 11 | 1:1, 1:3 |
| 2:255 | – | VERSE 1 | | | 2:255 |

Android corpus tests also pin: 2:35 is PARTIAL for رب (inside تَقْرَبَا) and highlights that word; `قوم` in 2:54
highlights «لقومه يقوم» as one range; `الم` in 2:1 highlights the word not the leading space; «الواقعة» →
surah 56, firstPage 534, no ayahs (on fixtures).

---

## 7. Downloadable packs (مكتبة التفاسير)

### 7.1 Catalog
- URL: `https://github.com/zahmee/natlu-data/releases/latest/download/catalog.json` (debug override allowed
  for a local `http://` server). Fallback chain: cached copy (`<packsDir>/catalog.json`) → bundled
  `assets/packs/catalog.json` (ship it in the iOS bundle). Fetched **only** when the library opens; no
  background fetch. Max 256 KiB; HTTP 200 required; on successful parse it replaces the cache atomically
  (write `.tmp`, rename).
- Format (`schema: 1`):
```json
{ "schema": 1, "packs": [ {
  "id": "ibn_kathir", "kind": "tafsir", "version": 1, "schema": 1,
  "title": "تفسير ابن كثير", "work": "تفسير القرآن العظيم", "author": "ابن كثير",
  "url": "https://github.com/zahmee/natlu-data/releases/download/packs-2026.11.08/ibn_kathir-v1.db.gz",
  "sha256": "ad88919474a1be5cd2e0dfddc77991ec275eca55f9339286b028c7072f6ba368",
  "compressedBytes": 5477613, "installedBytes": 26415104, "minAppVersionCode": 58 } ] }
```
- Parsing: root `schema` must be 1…1 (else the whole catalog fails). Each pack is parsed independently and
  silently dropped if: `kind` ∉ {`tafsir`,`irab`}; `id` !~ `^[a-z0-9_]{1,40}$`; url not `https://`; sha256
  (lowercased) !~ `^[0-9a-f]{64}$`; compressedBytes ≤ 0; installedBytes ≤ 0; or any required key missing
  (`id, kind, url, sha256, compressedBytes, installedBytes, version, schema, title`). Optional `work`,
  `author` (default ""), `minAppVersionCode` (default 0). Dedupe by id (first wins).
- `needsNewerApp = appVersionCode < minAppVersionCode || schema > 1`. iOS needs its own notion of
  "appVersionCode" — recommend a build constant ≥ 68 so the current catalog (min 58) is accepted.
- Current bundled catalog: ibn_kathir (5.48 MB → 26.4 MB), tabari (8.18 → 41.2 MB), baghawi (3.53 → 18.2),
  qurtubi (5.18 → 20.7), shawkani (3.24 → 13.4), ibn_ashur (7.56 → 30.0), irab (`kind: irab`, 1.99 → 17.1).
  Licences: first three + irab CC BY 4.0 (Tafsir Center); qurtubi/shawkani/ibn_ashur CC BY‑NC‑SA 4.0 (OpenITI).

### 7.2 Pack file format (gzip of one SQLite file, schema 1, `PRAGMA user_version = 1`)
```sql
CREATE TABLE pack_meta (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL);
-- tafsir packs:
CREATE TABLE passage (row_id INTEGER PRIMARY KEY, group_id INTEGER NOT NULL, surah INTEGER NOT NULL,
  from_ayah INTEGER NOT NULL, to_ayah INTEGER NOT NULL, kind TEXT NOT NULL, text TEXT NOT NULL, notes TEXT NOT NULL);
CREATE INDEX passage_group ON passage(group_id);
CREATE TABLE ayah_group (ayah_key INTEGER PRIMARY KEY, group_id INTEGER NOT NULL);
-- irab packs:
CREATE TABLE ayah_text (ayah_key INTEGER PRIMARY KEY, text TEXT NOT NULL, notes TEXT NOT NULL);
```
`ayah_key = surah*1000 + ayah`; all 6236 ayahs covered. In tafsir packs each row is its own group
(`group_id = row_id`), kind is always `تفسير آية`; an ayah without its own row points to the group of the
row that explains it (then `hasOwnTafsir` is false → "الموضع الذي تقع فيه" lead). `text` may have `⟦n⟧`
anchors and `{…}`; `notes` one per line.
pack_meta required keys: `pack_id, kind, version, schema, title, credit, changes, license, license_url,
source_url, source_rows_sha256` (+ `work`, `author`). App reads `pack_id, kind, version, schema, title,
work, author, credit, changes`.

Queries:
```sql
-- tafsir
SELECT from_ayah, to_ayah, kind, text, notes FROM passage
WHERE group_id = (SELECT group_id FROM ayah_group WHERE ayah_key = ?) ORDER BY row_id;
-- irab
SELECT text, notes FROM ayah_text WHERE ayah_key = ?;
```

### 7.3 On-device storage
Directory `packs/` in app files (iOS: Application Support/packs, exclude from iCloud backup). Files:
`<id>.db` (installed), `<id>.gz.part` (resumable download), `<id>.db.tmp` (unpacked, pre-check),
`catalog.json` (cache). Installed list = scan `*.db`, read `pack_meta`; valid only if `pack_id` exists, file
name == `<pack_id>.db`, `schema` ≤ 1, kind known, version int. `InstalledPack(id, kind, version, title, work,
author, credit, changes, bytes = file size)`. Reads use shared read-only handles under a read lock;
install/delete take the write lock and close the handle first.

### 7.4 Download → verify → install
1. Free-space check: `(compressed − existing part length) + installed + 5 MiB` must be available, else
   error `space`.
2. Resumable download to `<id>.gz.part`: if part > expected → delete & restart; if == expected → skip.
   Request headers: `User-Agent: Natlu (Android)` (iOS: e.g. `Natlu (iOS)`), `Accept-Encoding: identity`,
   `Range: bytes=<from>-` when resuming. Redirects followed manually (max 5), every hop must stay HTTPS.
   Connect timeout 15 s, read timeout 30 s. Response: 206 with `Content-Range` start (regex
   `bytes\s+(\d+)-\d+/(?:\d+|\*)`) == from → append; 200 → restart from 0; 416 → delete part, IOError;
   other → IOError. Writing more than `compressedBytes` → integrity error. Final size ≠ expected → IOError.
   Progress reported at most every 500 ms. 64 KiB buffers.
3. Phase "verify": SHA‑256 of the `.gz` must equal catalog sha256 (case-insensitive) else delete part →
   error `corrupt`.
4. Gunzip to `<id>.db.tmp`, refusing more than `installed + installed/10` bytes (integrity error).
5. Check: open read-only, `PRAGMA quick_check` == `ok`, pack_meta `pack_id == id`, `version ==
   String(catalog version)`, schema ≤ 1, kind known. Else integrity error (`corrupt`).
6. Install: close handle, rename tmp → `<id>.db` (replace older version; old one stays readable until
   here). Delete part; refresh installed list. Always delete tmp at the end.
- Network errors are retried with exponential backoff starting 30 s, up to 5 attempts, then error `network`.
- Android runs this in WorkManager (unique work per pack, REPLACE policy, network constraint
  CONNECTED or UNMETERED by mobile-data policy, storage-not-low) with a progress notification
  «تنزيل {title}», «{done} من {total}» / «يبدأ التنزيل…», action «إلغاء». iOS: use a background
  `URLSession` download task (resume data replaces the manual Range logic, but keep the SHA‑256 /
  gunzip-limit / quick_check / meta checks identical).
- Mobile data policy (shared with recitation): `ask` (default) | `allow` | `wifi`. When `ask` and on a
  metered network the library asks «التنزيل ببيانات الجوال؟» / «أنت متصل ببيانات الجوال، وحجم {title}
  {size}. يمكنك تنزيله الآن، أو تركه ينتظر شبكة واي فاي.» with «نزّل الآن» (this download may use cellular)
  / «انتظر الواي فاي». (iOS: `allowsExpensiveNetworkAccess`.)
- Cancel: cancel task, delete part and tmp. Delete: cancel, delete db/part/tmp, refresh.

### 7.5 Library screen
Opened from the sheet's sources menu («تنزيل تفاسير أخرى»), the pack "deleted" page, and Settings → التطبيق →
«مكتبة التفاسير». Full-screen, top bar «مكتبة التفاسير». Intro: «كتب تُنزَّل مرة واحدة ثم تُقرأ دون اتصال من
قائمة «المصادر» في نافذة التفسير. لا يُنزَّل شيء إلا حين تطلبه.» Entries = union of catalog ids and installed
ids, sorted by PACK_ORDER. Empty + loading → spinner; empty → «تعذر جلب قائمة الكتب. تحقق من الاتصال ثم افتح
المكتبة مرة أخرى.»; offline (fetch failed but cached list shown) → «لا اتصال الآن، فهذه القائمة من آخر مرة.
يحتاج التنزيل إلى اتصال.» Footer: «تُنزَّل الكتب من مستودع التطبيق على GitHub، ونصوصها من قاعدة بيانات مركز تفسير
للدراسات القرآنية. لا يرسل التطبيق عنك شيئاً، لكن خادم التنزيل يرى عنوان اتصالك كما يراه أي موقع.»

Entry panel: title, subtitle = [work, author] non-blank and ≠ title joined « — », book icon; sizes line
«التنزيل {compressed} • على الجهاز {installed bytes or catalog installedBytes}». State:
- downloading: progress bar + «{bytes} من {total}» + «إلغاء»;
- verifying: indeterminate bar + «يتحقق من الملف ويجهّزه…»;
- queued: `waitsForWifi` → «بانتظار شبكة واي فاي»; failedAttempts > 0 → «تعذّر الاتصال، ستُعاد المحاولة
  تلقائيًا…»; else «في الانتظار…»; + «إلغاء»;
- failed: `space` «لا توجد مساحة كافية على الجهاز.», `corrupt` «وصل الملف تالفاً، فلم يُحفظ.», else «تعذر
  التنزيل. تحقق من الاتصال ثم أعد المحاولة.» + «إعادة المحاولة»;
- idle: not installed & too new → «يتطلب إصداراً أحدث من التطبيق.»; not installed → «تنزيل»; installed →
  «تتوفر نسخة أحدث منه.» (bold, + «تحديث») when catalog version > installed version and not too new, else
  «منزّل على الجهاز.»; + «حذف» (confirm «حذف {title}؟» / «سيُحذف من الجهاز، ويمكنك تنزيله مرة أخرى متى شئت.»,
  buttons «حذف» / «إلغاء»).
Byte sizes use the app's `formatByteSize` (Arabic, e.g. «٥٫٢ ميغابايت»).

---

## 8. Notes (ملاحظاتي)

Storage: app database (Room `AppDatabase`, v4 migration), table:
```sql
CREATE TABLE IF NOT EXISTS notes (surah INTEGER NOT NULL, ayah INTEGER NOT NULL, text TEXT NOT NULL,
  createdAt INTEGER NOT NULL, updatedAt INTEGER NOT NULL, PRIMARY KEY(surah, ayah));
```
- One note per place. `ayah = 0` (`SURAH_NOTE`) = note on the whole surah. Valid place: surah 1…114 and
  ayah 0…ayahCount(surah). Times are epoch milliseconds. `MAX_TEXT = 10_000` chars.
- `save(surah, ayah, text)`: `clean = text.trimmed.prefix(10_000).trimmed`; empty → delete; else upsert keeping
  the original `createdAt` (now if new), `updatedAt = now`. Ordering everywhere: `ORDER BY surah, ayah`
  (surah note first). Observed live (list, page marks, restore).
- Backup JSON (`notes` array of `{surah, ayah, text, createdAt, updatedAt}`); restore validates (≤ 6350
  notes, valid place, non-blank, ≤ 10000, times ≥ 0, unique place) with errors «عدد الملاحظات في النسخة كبير
  جداً.», «تحتوي النسخة على ملاحظة غير صالحة.», «تحتوي النسخة على ملاحظتين في الموضع نفسه.»; merge = per place
  keep the larger `updatedAt`. (Backup format is detailed in the backup spec.)
- **Entry**: ayah action card → «ملاحظة ▾» menu: «ملاحظة على هذه الآية» / «ملاحظتك على هذه الآية» (filled
  icon if exists) and the surah equivalent; colour `NoteColor #8D6E63`. More menu → «ملاحظاتي».
- **Page mark**: a dot beside the ayah-end marker for noted ayahs: center =
  `(centerX + r, centerY − r)` with `r = 0.42 × lineHeight` (line = the rect containing the center, else
  last rect), radius `0.12 × lineHeight` (image px × scale); `NoteColor` with alpha = opacity; blend
  Multiply on light pages, Screen on dark pages. Settings: `show_note_marks` (default true),
  `note_mark_opacity` percent 10…100, default 45 (Settings → الواجهة → «علامة الملاحظات»).
- **Editor** (dialog, not dismissable by outside tap): title = `notePlaceTitle` («الآية {n} من سورة {name}» or
  «سورة {name}»); corner buttons: mic («إملاء الملاحظة بالصوت», speech recognition `ar-SA`, prompt «تكلّم
  بملاحظتك», inserts at cursor with a leading space if needed) and expand/collapse to full screen
  («تكبير خانة الملاحظة» / «تصغير خانة الملاحظة»). Quote of the ayah (reading font, centered, 3 lines / 2 in
  full screen). Field placeholder «اكتب ملاحظتك أو تأملك هنا», 5–12 lines, cursor at end, capped at 10000.
  New note focuses the field; an existing one opens with the keyboard down. «آخر تعديل {relativeTime}».
  Buttons: «حفظ»; «حذف» (only if exists, red) → confirm «حذف الملاحظة؟» / «ستُحذف الملاحظة على {place} ولا
  يمكن استرجاعها إلا من نسخة احتياطية.» / «حذف» / «إبقاء»; «إلغاء» discards. **Any other dismissal (Back)
  saves** if the cleaned text changed.
  Dictation errors: «تعذر الإملاء الصوتي: يحتاج اتصالًا بالإنترنت.», «لم يُلتقط كلام واضح. حاول مرة أخرى.»,
  «تعذر استعمال الميكروفون.», «تعذر الإملاء الصوتي. حاول مرة أخرى.», unavailable: «الإملاء الصوتي غير متاح على
  هذا الجهاز. يمكنك استعمال ميكروفون لوحة المفاتيح.» (iOS: `SFSpeechRecognizer(locale: ar-SA)` or rely on
  keyboard dictation.)
- **Notes screen**: top bar «ملاحظاتي», subtitle «{count} ملاحظة». Empty: «لم تكتب ملاحظة بعد.\nاضغط مطولًا على
  آية، ثم «ملاحظة» لتكتب على الآية أو على سورتها.» Search field «ابحث في ملاحظاتك»: needle =
  `normalizeArabic(query.trimmed).lowercased()`; matches `normalizeArabic(text).lowercased().contains(needle)`
  or `normalizeArabic(surahName).contains(needle)`. Chips «ترتيب المصحف» (default; grouped under «سورة {name}»
  headers, place «على السورة كاملة» or «الآية {n}») / «الأحدث» (sorted by updatedAt desc, place =
  notePlaceTitle). No match: «لا توجد ملاحظة تطابق البحث.» Row: place + relative time, text (3 lines),
  edit ✎ («تعديل الملاحظة»); tap row → go to the ayah/surah.
- `relativeTime`: <1 min «الآن»; <60 min «قبل {دقيقة|دقيقتين|n دقائق|n دقيقة}»; <24 h «قبل {ساعة|ساعتين|n ساعات|n
  ساعة}»; <7 d «قبل {يوم|يومين|n أيام|n يوم}»; else absolute date-time (`syncDateTime`). Counting rule:
  1 → singular, 2 → dual, 3…10 → «{n} plural», else «{n} singular».

---

## 9. «آناء» (Ana'a) link

Ana'a (`com.sakinah.tasbih`) is a separate free adhkar/prayer app by the same publisher (tasbih counter,
prayer times, adhkar, calendar, qibla). Natlu only **launches** it on a chosen screen; no data is exchanged.

Android contract: explicit intent action `com.sakinah.tasbih.action.OPEN` to package `com.sakinah.tasbih`
(debug also `com.sakinah.tasbih.preview`) with extra `com.sakinah.tasbih.extra.DESTINATION` = destination id;
default destination `today`. Status: `Ready` (answers the contract) / `Old` (installed, launcher intent only,
opens its home) / `Missing`; re-evaluated on every resume. Store fallback: Play
`market://details?id=com.sakinah.tasbih`, then `https://play.google.com/store/apps/details?id=com.sakinah.tasbih`.

Shortcuts (order fixed): `tasbih` «المسبحة», `prayer` «مواقيت الصلاة», `adhkar` «الأذكار», `calendar` «التقويم»,
`qibla` «القبلة», `today` «اليوم»; bodies «يفتح آناء على {المسبحة|مواقيت الصلاة|مكتبة الأذكار|تقويم الشهر
الحالي|اتجاه القبلة|صفحة اليوم}.». Defaults on: tasbih, prayer.
More-menu logic: Missing or switch off → nothing; Old → single «آناء» item; Ready → chosen shortcuts (if none
chosen → single «آناء» item).
Settings (القائمة tab → section «آناء», body «تطبيق الأذكار والصلاة من الناشر نفسه. افتحه من قائمة المزيد على
الشاشة التي تختارها.»): Missing → note «آناء غير مثبّت على هذا الجهاز، فلا يظهر في القائمة. وإذا ثبّته ظهر فيها
وحده.» + «ثبّت آناء من المتجر» («مجاني، للأذكار والمسبحة ومواقيت الصلاة والتقويم.»); otherwise switch
«إظهار آناء في قائمة المزيد» (body «سطر واحد يفتح آناء.» if Old else «الاختصارات التي تختارها أدناه.»); Old →
note «هذا الإصدار من آناء يُفتح على شاشته الرئيسية فقط. حدّثه لتفتحه مباشرة على المسبحة أو الصلاة أو غيرهما.»
+ «حدّث آناء من المتجر» («بعد التحديث تظهر الاختصارات هنا.»); Ready + switch on → one toggle per shortcut.
Store failure toast: «تعذّر فتح المتجر. تأكد من وجود متجر أو متصفح على الجهاز.» Prefs (device-local):
`anaa_in_menu` (default true), `anaa_shortcuts` (string set, default {tasbih, prayer}).

**iOS:** there is no package query. Only port this if Ana'a has an iOS build with a URL scheme / universal
link (unknown; needs confirmation from the publisher). Otherwise hide the feature, or implement only
"open App Store page". If a scheme exists, `Missing/Ready` = `UIApplication.canOpenURL` (scheme listed in
`LSApplicationQueriesSchemes`); there is no "Old" state.

---

## 10. Porting checklist
- [ ] Bundle `quran_content_v4.db`, `center_extras_v4.db`, `ayah_regions.json`, `packs/catalog.json` unchanged.
- [ ] Port `normalizeArabic`, `lightStemArabic`, `alignWords`, `AyahSearchIndex`, `RootSearch` on UTF‑16/scalar
      arrays; port Android unit tests + corpus tests; check §6.9 values.
- [ ] Port `TafsirPassage` / `TafsirRowKind` / `MuyassarText` / `MukhtasarText` / `SharedText` / `SurahCardText`
      with their tests (`app/src/test/.../data/content/*`).
- [ ] Explanation sheet with pinned pager, sources menu, nozool bar, step bar, text tools, share envelopes.
- [ ] Pack catalog parse rules, download pipeline with identical integrity checks, library screen.
- [ ] Notes table + editor + list + page marks; include in backup.
- [ ] Ana'a: decide iOS behaviour.
