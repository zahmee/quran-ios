import SwiftUI

/// Inline styling rules shared by the tafsir sources (spec 02 §4.4).
enum TextFormatting {
    // swiftlint:disable force_try
    nonisolated(unsafe) private static let saadi = try! NSRegularExpression(pattern: "\\{[^{}\\n]*\\}|⟦(\\d+)⟧")
    nonisolated(unsafe) private static let ayaSpan = try! NSRegularExpression(
        pattern: "<span\\s+class=['\"]aya['\"]>(.*?)</span>", options: [.caseInsensitive, .dotMatchesLineSeparators])
    nonisolated(unsafe) private static let gloss = try! NSRegularExpression(pattern: "_([^_\\n]+)_")
    nonisolated(unsafe) private static let ornate = try! NSRegularExpression(pattern: "﴿[^﴾]*﴾")
    // swiftlint:enable force_try

    /// Sa'di style: `{…}` quotes in accent SemiBold, `⟦n⟧` → small superscript «(n)».
    static func saadi(_ text: String, accent: Color, size: CGFloat) -> AttributedString {
        var out = AttributedString()
        let ns = text as NSString
        var cursor = 0
        for m in saadi.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += plain(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)), size)
            if m.range(at: 1).location != NSNotFound {
                var note = AttributedString("(\(Arabic.digits(ns.substring(with: m.range(at: 1)))))")
                note.font = AppFont.reading(size * 0.7)
                note.foregroundColor = accent
                note.baselineOffset = size * 0.35
                out += note
            } else {
                out += styled(ns.substring(with: m.range), accent, size)
            }
            cursor = m.range.location + m.range.length
        }
        out += plain(ns.substring(from: cursor), size)
        return out
    }

    /// Muyassar: `<span class='aya'>…</span>` → accent bold; tags removed.
    static func muyassar(_ html: String, accent: Color, size: CGFloat) -> AttributedString {
        replace(ayaSpan, in: html, accent: accent, size: size)
    }

    static func muyassarPlain(_ html: String) -> String {
        ayaSpan.stringByReplacingMatches(in: html, range: NSRange(location: 0, length: (html as NSString).length), withTemplate: "$1")
    }

    /// Mukhtasar: `_word_` → accent SemiBold without the underscores.
    static func mukhtasar(_ raw: String, accent: Color, size: CGFloat) -> AttributedString {
        replace(gloss, in: raw, accent: accent, size: size)
    }

    /// `﴿…﴾` quotes in accent (page fawaed).
    static func ornate(_ text: String, accent: Color, size: CGFloat) -> AttributedString {
        var out = AttributedString()
        let ns = text as NSString
        var cursor = 0
        for m in ornate.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += plain(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)), size)
            out += styled(ns.substring(with: m.range), accent, size)
            cursor = m.range.location + m.range.length
        }
        out += plain(ns.substring(from: cursor), size)
        return out
    }

    private static func replace(_ regex: NSRegularExpression, in text: String, accent: Color, size: CGFloat) -> AttributedString {
        var out = AttributedString()
        let ns = text as NSString
        var cursor = 0
        for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += plain(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)), size)
            out += styled(ns.substring(with: m.range(at: 1)), accent, size)
            cursor = m.range.location + m.range.length
        }
        out += plain(ns.substring(from: cursor), size)
        return out
    }

    private static func plain(_ s: String, _ size: CGFloat) -> AttributedString {
        var a = AttributedString(s)
        a.font = AppFont.reading(size)
        return a
    }

    private static func styled(_ s: String, _ accent: Color, _ size: CGFloat) -> AttributedString {
        var a = AttributedString(s)
        a.font = AppFont.reading(size, bold: true)
        a.foregroundColor = accent
        return a
    }

    /// Search snippet: trims leading words when the first highlight is far in (spec 02 §6.8).
    static func snippet(_ text: String, highlights: [NSRange], accent: Color, size: CGFloat) -> AttributedString {
        let units = Array(text.utf16)
        var end = units.count
        while end > 0, units[end - 1] == 0x20 { end -= 1 }
        var begin = 0
        while begin < end, units[begin] == 0x20 { begin += 1 }
        var prefix = ""
        if let first = highlights.first?.location {
            var starts: [Int] = []
            for i in begin..<min(first, end) where (i == begin || units[i - 1] == 0x20) && units[i] != 0x20 { starts.append(i) }
            if starts.count > 6 { begin = starts[starts.count - 3]; prefix = "… " }
        }
        var out = plain(prefix, size)
        var cursor = begin
        for r in highlights.sorted(by: { $0.location < $1.location }) {
            let s = max(r.location, cursor), e = min(r.location + r.length, end)
            guard s < e else { continue }
            out += plain(String(utf16CodeUnits: Array(units[cursor..<s]), count: s - cursor), size)
            var h = AttributedString(String(utf16CodeUnits: Array(units[s..<e]), count: e - s))
            h.font = AppFont.reading(size)
            h.foregroundColor = accent
            h.backgroundColor = accent.opacity(0.14)
            out += h
            cursor = e
        }
        if cursor < end { out += plain(String(utf16CodeUnits: Array(units[cursor..<end]), count: end - cursor), size) }
        return out
    }
}

/// Collapsible «حواشي المحقق (n)» list.
struct NotesToggle: View {
    let notes: [String]
    var size: CGFloat = 13
    @State private var open = false
    @Environment(\.appColors) private var colors

    var body: some View {
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Button { withAnimation(.easeInOut(duration: 0.2)) { open.toggle() } } label: {
                    HStack(spacing: 4) {
                        Text("حواشي المحقق (\(Arabic.digits(notes.count)))").font(AppFont.ui(13, .semibold))
                        Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(colors.primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(open ? "طيّ الحواشي" : "إظهار الحواشي")
                if open {
                    ForEach(Array(notes.enumerated()), id: \.offset) { i, note in
                        Text("(\(Arabic.digits(i + 1))) \(note)")
                            .font(AppFont.reading(size)).foregroundStyle(colors.onSurfaceVariant)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}
