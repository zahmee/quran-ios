import Foundation

enum Arabic {
    private static let digits: [Character] = ["٠", "١", "٢", "٣", "٤", "٥", "٦", "٧", "٨", "٩"]

    /// Western digits → Arabic-Indic digits, no grouping (spec 01 §20).
    static func digits(_ value: Int) -> String {
        digits(String(value))
    }

    static func digits(_ text: String) -> String {
        String(text.map { ch in
            if let v = ch.wholeNumberValue, ch.isASCII { return digits[v] }
            return ch
        })
    }

    static func percent(_ value: Int) -> String { digits(value) + "٪" }

    /// Accepts Western, Arabic-Indic and Persian digits; ignores anything else.
    static func parseInt(_ text: String) -> Int? {
        let western = text.compactMap { ch -> Character? in
            guard let v = ch.wholeNumberValue else { return nil }
            return Character(String(v))
        }
        return western.isEmpty ? nil : Int(String(western))
    }

    /// `m:ss` or `h:mm:ss` in Arabic digits.
    static func duration(_ seconds: Int) -> String {
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        let text = h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%d:%02d", m, s)
        return digits(text)
    }

    /// 12-hour `h:mm ص|م`.
    static func clock(_ date: Date) -> String {
        let cal = Calendar(identifier: .gregorian)
        let comps = cal.dateComponents([.hour, .minute], from: date)
        let hour24 = comps.hour ?? 0
        var hour = hour24 % 12
        if hour == 0 { hour = 12 }
        let text = String(format: "%d:%02d", hour, comps.minute ?? 0)
        return digits(text) + (hour24 < 12 ? " ص" : " م")
    }
}
