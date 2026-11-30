import SwiftUI

/// «الذهاب إلى صفحة» (spec 01 §6.9): digits only (Western or Arabic-Indic), at most 4, «اذهب»
/// enabled for 1…604. A sheet with its own state, so nothing the reader redraws can clear the field.
struct GoToPageSheet: View {
    let current: Int
    let onGo: (Int) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appColors) private var colors

    static func page(from text: String) -> Int? {
        guard let n = Arabic.parseInt(text), (1...QuranData.pageCount).contains(n) else { return nil }
        return n
    }

    /// Keeps digits only, converts Arabic-Indic to Western, at most 4.
    static func filtered(_ text: String) -> String {
        String(text.compactMap(Arabic.westernDigit).prefix(4))
    }

    private var page: Int? { Self.page(from: text) }

    var body: some View {
        VStack(spacing: 16) {
            Text("الذهاب إلى صفحة").font(AppFont.ui(18, .bold)).foregroundStyle(colors.onSurface)
            TextField("رقم الصفحة (١ – ٦٠٤)", text: $text)
                .keyboardType(.numberPad)
                .focused($focused)
                .multilineTextAlignment(.center)
                .font(AppFont.ui(22, .semibold))
                .foregroundStyle(colors.onSurface)
                .padding(.horizontal, 14)
                .frame(height: 54)
                .background(colors.surfaceVariant.opacity(0.7), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(page == nil && !text.isEmpty ? colors.error : colors.primary.opacity(0.4)))
                .onChange(of: text) { _, new in
                    let clean = Self.filtered(new)
                    if clean != new { text = clean }
                }
                .onSubmit(go)
                .accessibilityLabel("رقم الصفحة")
            Text(!text.isEmpty && page == nil ? "اكتب رقماً من ١ إلى ٦٠٤" : "أنت الآن في الصفحة \(Arabic.digits(current))")
                .font(AppFont.bodySmall)
                .foregroundStyle(!text.isEmpty && page == nil ? colors.error : colors.onSurfaceVariant)
            HStack(spacing: 12) {
                Button { dismiss() } label: {
                    Text("إلغاء").font(AppFont.ui(16, .semibold)).frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.bordered)
                Button(action: go) {
                    Text("اذهب").font(AppFont.ui(16, .semibold)).frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .disabled(page == nil)
            }
        }
        .padding(20)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .onAppear { focused = true }
    }

    private func go() {
        guard let page else { return }
        dismiss()
        onGo(page)
    }
}
