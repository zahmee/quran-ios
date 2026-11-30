import Observation
import SwiftUI

/// The built-in explanation sources (spec 02 §4.1). Downloadable packs come later as `pack:<id>`.
enum ExplanationSource: String, CaseIterable, Identifiable, Sendable {
    case saadi, mukhtasar, muyassar, meanings, tajweed
    case pageFawaed = "page_fawaed"
    case surahCard = "surah_card"

    var id: String { rawValue }

    var menuLabel: String {
        switch self {
        case .saadi: "تفسير السعدي"
        case .mukhtasar: "المختصر في التفسير"
        case .muyassar: "التفسير الميسر"
        case .meanings: "معاني الكلمات"
        case .tajweed: "التجويد"
        case .pageFawaed: "فوائد الصفحة"
        case .surahCard: "عن السورة"
        }
    }

    var shareTitle: String {
        switch self {
        case .mukhtasar: "المختصر في تفسير القرآن الكريم"
        case .tajweed: "أحكام التجويد"
        default: menuLabel
        }
    }

    var credit: String {
        switch self {
        case .saadi: Credits.saadi
        case .mukhtasar: Credits.mukhtasar
        case .muyassar: Credits.muyassar
        case .meanings: Credits.gharib
        case .tajweed: Credits.tajweed
        case .pageFawaed: Credits.fawaed
        case .surahCard: Credits.surahCard
        }
    }

    static let maxPinned = 4
}

/// A source page: one of the built-ins, or a downloaded book (`pack:<id>`).
enum SourceRef: Hashable, Identifiable, Sendable {
    case builtIn(ExplanationSource)
    case pack(String)

    static let defaultPinned: [SourceRef] = [.builtIn(.saadi), .builtIn(.mukhtasar), .builtIn(.muyassar), .builtIn(.meanings)]

    var id: String { rawValue }

    var rawValue: String {
        switch self {
        case .builtIn(let s): s.rawValue
        case .pack(let id): "pack:\(id)"
        }
    }

    init?(raw: String) {
        let raw = raw.trimmingCharacters(in: .whitespaces)
        if raw.hasPrefix("pack:") {
            let id = String(raw.dropFirst(5))
            guard !id.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            self = .pack(id)
        } else if let s = ExplanationSource(rawValue: raw) {
            self = .builtIn(s)
        } else {
            return nil
        }
    }
}

enum Credits {
    static let licensed = "من قاعدة بيانات مركز تفسير للدراسات القرآنية (https://tafsir.net)، برخصة المشاع الإبداعي CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/)"
    static let saadi = "المصدر: تفسير السعدي، \(licensed)، مع تعديلات في العرض وتصحيحات يسيرة."
    static let supplement = "وفيه تكملة من موسوعة القرآن الكريم (QuranEnc.com، الإصدار 1.0.0)."
    static let mukhtasar = "المصدر: المختصر في تفسير القرآن الكريم، \(licensed)، مع إبراز الكلمات المفسَّرة وإصلاح علامات يسيرة."
    static let fawaed = "المصدر: فوائد «المختصر في تفسير القرآن الكريم»، \(licensed)."
    static let surahCard = "المصدر: \(licensed)."
    static let tajweed = "المصدر: أحكام التجويد، \(licensed)، مع إصلاح يسير في التنسيق."
    static let muyassar = "المصدر: التفسير الميسر، الإصدار 3.0 — مجمع الملك فهد لطباعة المصحف الشريف."
    static let gharib = "المصدر: الميسر في غريب القرآن الكريم، الطبعة الثانية — مجمع الملك فهد لطباعة المصحف الشريف."
}

/// State of the open explanation sheet: the ayah, the loaded content and the chosen source.
@MainActor
@Observable
final class ExplanationModel {
    enum LoadState { case loading, loaded(AyahExplanation), failed }

    static let textScales = [60, 70, 85, 100, 115, 130, 150, 175]

    private(set) var marker: AyahMarker
    private(set) var state: LoadState = .loading
    private(set) var fawaed: [String]?
    private(set) var surahCard: SurahCard?
    private(set) var surahCardLoaded = false
    private(set) var tajweed: TajweedNote?
    private(set) var tajweedLoaded = false

    var source: SourceRef { didSet { UserDefaults.standard.set(source.rawValue, forKey: "explanation_source") } }
    var pinned: [SourceRef] {
        didSet { UserDefaults.standard.set(pinned.map(\.rawValue).joined(separator: ","), forKey: "pinned_sources") }
    }
    var textScale: Int { didSet { UserDefaults.standard.set(textScale, forKey: "explanation_text_scale") } }

    @ObservationIgnored private var job: Task<Void, Never>?

    init(marker: AyahMarker) {
        self.marker = marker
        let d = UserDefaults.standard
        let stored = d.string(forKey: "explanation_source").flatMap(SourceRef.init(raw:)) ?? .builtIn(.saadi)
        source = Self.isAvailable(stored) ? stored : .builtIn(.saadi)
        if let raw = d.string(forKey: "pinned_sources") {
            var seen: [SourceRef] = []
            for id in raw.split(separator: ",") {
                if let s = SourceRef(raw: String(id)), !seen.contains(s) { seen.append(s) }
            }
            pinned = Array(seen.prefix(ExplanationSource.maxPinned))
        } else {
            pinned = SourceRef.defaultPinned
        }
        let scale = d.object(forKey: "explanation_text_scale") as? Int ?? 100
        textScale = Self.textScales.min { abs($0 - scale) < abs($1 - scale) } ?? 100
        load()
    }

    static func isAvailable(_ s: SourceRef) -> Bool {
        if case .pack(let id) = s { return PackStore.shared.installed[id] != nil }
        return true
    }

    /// Pinned sources still available (deleted packs dropped), plus the current one if it isn't pinned.
    var visiblePinned: [SourceRef] { pinned.filter(Self.isAvailable) }

    var pages: [SourceRef] {
        let visible = visiblePinned
        return visible.contains(source) ? visible : visible + [source]
    }

    func title(of s: SourceRef) -> String {
        switch s {
        case .builtIn(let b): b.menuLabel
        case .pack(let id): PackStore.shared.installed[id]?.title ?? PackStore.shared.catalogEntry(id)?.title ?? "المصادر"
        }
    }

    // MARK: Pack text (loaded for the selected pack only)

    private(set) var packPassages: [String: TafsirPassage] = [:]
    private(set) var packLoaded: Set<String> = []

    func loadPack(_ id: String) {
        let key = "\(id)|\(marker.verseKey)"
        guard !packLoaded.contains(key) else { return }
        let m = marker
        Task {
            let passage = await PackStore.shared.passage(pack: id, surah: m.surahNumber, ayah: m.ayahNumber)
            guard m == marker else { return }
            if let passage { packPassages[key] = passage }
            packLoaded.insert(key)
        }
    }

    func packPassage(_ id: String) -> (loaded: Bool, passage: TafsirPassage?) {
        let key = "\(id)|\(marker.verseKey)"
        return (packLoaded.contains(key), packPassages[key])
    }

    var fontSize: CGFloat { 18 * CGFloat(textScale) / 100 }

    func stepScale(_ delta: Int) {
        guard let i = Self.textScales.firstIndex(of: textScale) else { return }
        textScale = Self.textScales[min(max(i + delta, 0), Self.textScales.count - 1)]
    }

    /// Returns a toast message when the pin limit is reached.
    func togglePin(_ s: SourceRef) -> String? {
        pinned = visiblePinned
        if let i = pinned.firstIndex(of: s) { pinned.remove(at: i); return nil }
        guard pinned.count < ExplanationSource.maxPinned else { return "يمكن تثبيت ٤ مصادر على الأكثر؛ ألغِ تثبيت أحدها أولًا." }
        pinned.append(s)
        return nil
    }

    func show(_ marker: AyahMarker) {
        self.marker = marker
        load()
    }

    func load() {
        job?.cancel()
        state = .loading
        fawaed = nil
        surahCardLoaded = false
        tajweedLoaded = false
        let m = marker
        job = Task {
            let result = await Task.detached(priority: .userInitiated) { () -> (AyahExplanation?, [String], SurahCard?, TajweedNote?) in
                let repo = ContentRepository.shared
                return (try? repo.explanation(surah: m.surahNumber, ayah: m.ayahNumber),
                        repo.pageFawaed(m.page), repo.surahCard(m.surahNumber),
                        repo.tajweed(surah: m.surahNumber, ayah: m.ayahNumber))
            }.value
            guard !Task.isCancelled, m == marker else { return }
            state = result.0.map(LoadState.loaded) ?? .failed
            fawaed = result.1
            surahCard = result.2
            surahCardLoaded = true
            tajweed = result.3
            tajweedLoaded = true
        }
    }

    // MARK: Copy / share text (spec 02 §4.5)

    var shareTitle: String {
        switch source {
        case .builtIn(let s): s.shareTitle
        case .pack(let id): title(of: .pack(id))
        }
    }

    func shareText(surahAyahCount: Int) -> String? {
        let m = marker
        let builtIn: ExplanationSource
        switch source {
        case .pack(let id):
            guard let passage = packPassage(id).passage else { return nil }
            let content = passage.shareText.isEmpty ? (passage.rows.first?.plainText ?? "") : passage.shareText
            guard !content.isEmpty else { return nil }
            let credit = PackStore.shared.installed[id]?.credit ?? ""
            return "\(shareTitle)\nسورة \(m.surahNameAr) • الآية \(Arabic.digits(m.ayahNumber))\n\n\(SharedText.limit(content))\n\n\(credit)"
        case .builtIn(let b): builtIn = b
        }
        switch builtIn {
        case .tajweed:
            guard let t = tajweed else { return nil }
            let place = t.toAyah > t.fromAyah ? "الآيات \(Arabic.digits(t.fromAyah))–\(Arabic.digits(t.toAyah))" : "الآية \(Arabic.digits(m.ayahNumber))"
            return "أحكام التجويد\nسورة \(m.surahNameAr) • \(place)\n\n\(t.text)\n\n\(Credits.tajweed)"
        case .pageFawaed:
            guard let f = fawaed, !f.isEmpty else { return nil }
            return "فوائد الصفحة \(Arabic.digits(m.page))\n\n" + f.map { "• " + $0 }.joined(separator: "\n") + "\n\n\(Credits.fawaed)"
        case .surahCard:
            guard let c = surahCard else { return nil }
            return "عن سورة \(m.surahNameAr)\n\n\(c.summary(name: m.surahNameAr, ayahCount: surahAyahCount))\n\n\(Credits.surahCard)"
        default: break
        }
        guard case .loaded(let e) = state else { return nil }
        var credit = builtIn.credit
        let content: String?
        switch builtIn {
        case .muyassar: content = e.muyassar.map(TextFormatting.muyassarPlain)
        case .saadi:
            content = e.saadi?.shareText
            if e.saadi?.sharesSupplement == true { credit += " " + Credits.supplement }
        case .mukhtasar: content = e.mukhtasar.map(MukhtasarText.plain)
        case .meanings: content = e.meanings.isEmpty ? nil : e.meanings.map { "\($0.word): \($0.meaning)" }.joined(separator: "\n\n")
        default: content = nil
        }
        guard let content, !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return "\(builtIn.shareTitle)\nسورة \(m.surahNameAr) • الآية \(Arabic.digits(m.ayahNumber))\n\n\(SharedText.limit(content))\n\n\(credit)"
    }
}
