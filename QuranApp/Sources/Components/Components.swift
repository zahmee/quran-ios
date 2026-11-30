import SwiftUI

/// Top bar for full-screen overlays: back chevron (points right in Arabic, as in iOS), title, optional subtitle.
struct MushafTopBar<Actions: View>: View {
    let title: String
    var subtitle: String?
    let onBack: () -> Void
    @ViewBuilder var actions: () -> Actions

    @Environment(\.appColors) private var colors

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onBack) {
                Image(systemName: "chevron.backward")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 48, height: 48)
            }
            .accessibilityLabel("رجوع")
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(AppFont.ui(16, .semibold)).lineLimit(1)
                if let subtitle {
                    Text(subtitle).font(AppFont.labelMedium).foregroundStyle(colors.onSurfaceVariant)
                }
            }
            Spacer(minLength: 0)
            actions()
        }
        .foregroundStyle(colors.onSurface)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(minHeight: 56)
        .background(colors.surface)
        .overlay(alignment: .bottom) { colors.outlineVariant.frame(height: 0.5) }
    }
}

extension MushafTopBar where Actions == EmptyView {
    init(title: String, subtitle: String? = nil, onBack: @escaping () -> Void) {
        self.init(title: title, subtitle: subtitle, onBack: onBack) { EmptyView() }
    }
}

/// Rounded card used for every settings / about section.
struct MushafPanel<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @Environment(\.appColors) private var colors

    var body: some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(colors.surface, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(colors.outlineVariant, lineWidth: 1))
    }
}

struct MushafIconBadge: View {
    let symbol: String
    var size: CGFloat = 36
    @Environment(\.appColors) private var colors

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size == 36 ? 17 : 15))
            .foregroundStyle(colors.primary)
            .frame(width: size, height: size)
            .background(colors.primaryContainer, in: RoundedRectangle(cornerRadius: 10))
    }
}

struct MushafSectionHeader: View {
    let symbol: String
    let title: String
    var body_: String?
    @Environment(\.appColors) private var colors

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            MushafIconBadge(symbol: symbol)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(AppFont.ui(16, .semibold)).foregroundStyle(colors.onSurface)
                if let body_ {
                    Text(body_).font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

struct MushafDivider: View {
    var padding: CGFloat = 10
    @Environment(\.appColors) private var colors
    var body: some View { colors.outlineVariant.frame(height: 0.5).padding(.vertical, padding) }
}

/// Segmented tabs with either text labels or icons.
struct MushafSegmentedTabs: View {
    struct Tab: Identifiable {
        let id: Int
        let label: String
        var symbol: String?
    }

    let tabs: [Tab]
    @Binding var selection: Int
    @Environment(\.appColors) private var colors

    var body: some View {
        HStack(spacing: 4) {
            ForEach(tabs) { tab in
                let on = tab.id == selection
                Button { selection = tab.id } label: {
                    Group {
                        if let symbol = tab.symbol {
                            Image(systemName: symbol).font(.system(size: 19))
                        } else {
                            Text(tab.label).font(AppFont.ui(14, on ? .semibold : .medium))
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(on ? colors.primary : colors.onSurfaceVariant)
                    .background {
                        if on {
                            RoundedRectangle(cornerRadius: 12).fill(colors.surface)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(colors.outlineVariant, lineWidth: 1))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.label)
            }
        }
        .padding(4)
        .background(colors.surfaceVariant, in: RoundedRectangle(cornerRadius: 16))
    }
}

/// Full-width tonal button used in About / settings panels.
struct TonalButton: View {
    let title: String
    var symbol: String?
    var tint: Color?
    let action: () -> Void
    @Environment(\.appColors) private var colors

    var body: some View {
        let c = tint ?? colors.primary
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol).font(.system(size: 16)) }
                Text(title).font(AppFont.ui(14, .semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .foregroundStyle(c)
            .background(c.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}

/// Transient capsule message (Android Toast).
struct ToastView: View {
    let text: String
    @Environment(\.appColors) private var colors

    var body: some View {
        Text(text)
            .font(AppFont.ui(14, .medium))
            .foregroundStyle(colors.inverseOnSurface)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(colors.inverseSurface.opacity(0.94), in: Capsule())
            .shadow(radius: 6)
            .padding(.bottom, 60)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
    }
}

/// Full-screen overlay container: top bar + scrolling content on the app background.
struct OverlayScreen<Content: View, Actions: View>: View {
    let title: String
    var subtitle: String?
    let onBack: () -> Void
    @ViewBuilder var actions: () -> Actions
    @ViewBuilder var content: () -> Content
    @Environment(\.appColors) private var colors

    var body: some View {
        VStack(spacing: 0) {
            MushafTopBar(title: title, subtitle: subtitle, onBack: onBack, actions: actions)
            content().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(colors.background.ignoresSafeArea())
    }
}

extension OverlayScreen where Actions == EmptyView {
    init(title: String, subtitle: String? = nil, onBack: @escaping () -> Void, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, subtitle: subtitle, onBack: onBack, actions: { EmptyView() }, content: content)
    }
}

/// Text fields under the app-wide right-to-left override draw typed text outside the box on
/// iOS 26+ (the field and SwiftUI disagree on which edge is "leading"), so a typed page number or
/// search looked like nothing was entered. Run the field itself left-to-right and right-align its
/// text explicitly: the two then agree, and Arabic still reads right to left inside it.
extension View {
    func arabicInput(alignment: TextAlignment = .trailing) -> some View {
        multilineTextAlignment(alignment)
            .environment(\.layoutDirection, .leftToRight)
    }
}

/// A destructive step confirmed by typing (a word or a password), as a sheet rather than a system
/// alert: alert text fields are unreliable under the app's right-to-left layout.
struct TypedConfirmSheet: View {
    let title: String
    let message: String
    let placeholder: String
    var secure = false
    let actionTitle: String
    /// Whether what was typed allows the action.
    let accepts: (String) -> Bool
    let onConfirm: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appColors) private var colors

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(AppFont.ui(18, .bold)).foregroundStyle(colors.onSurface)
            Text(message).font(AppFont.bodyMedium).foregroundStyle(colors.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
            Group {
                if secure { SecureField(placeholder, text: $text) } else { TextField(placeholder, text: $text) }
            }
            .font(AppFont.ui(17, .semibold))
            .foregroundStyle(colors.onSurface)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .arabicInput()
            .focused($focused)
            .padding(.horizontal, 14)
            .frame(height: 50)
            .background(colors.surfaceVariant.opacity(0.7), in: RoundedRectangle(cornerRadius: 14))
            HStack(spacing: 12) {
                Button { dismiss() } label: {
                    Text("إلغاء").font(AppFont.ui(16, .semibold)).frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.bordered)
                Button(role: .destructive) {
                    let value = text
                    dismiss()
                    onConfirm(value)
                } label: {
                    Text(actionTitle).font(AppFont.ui(16, .semibold)).frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .tint(colors.error)
                .disabled(!accepts(text))
            }
        }
        .padding(20)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .onAppear { focused = true }
    }
}

/// The iOS swipe-back: a drag that starts on the leading screen edge (the right edge in Arabic)
/// pulls the top screen away and closes it past a third of the width or on a quick flick.
/// A thin strip below the top bar, so it never takes taps meant for the back button.
struct EdgeSwipeBack: ViewModifier {
    var enabled = true
    /// How far the screen has been dragged toward its trailing side (≥ 0).
    let onChange: (CGFloat) -> Void
    /// Whether to close.
    let onEnd: (Bool) -> Void
    @Environment(\.layoutDirection) private var direction

    func body(content: Content) -> some View {
        content.overlay(alignment: .leading) {
            if enabled {
                GeometryReader { geo in
                    Color.clear
                        .frame(width: 22)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 6, coordinateSpace: .global)
                                .onChanged { onChange(distance($0)) }
                                .onEnded { v in
                                    let flick = (direction == .rightToLeft ? -1 : 1) * v.predictedEndTranslation.width
                                    onEnd(distance(v) > geo.size.width * 0.33 || flick > geo.size.width * 0.6)
                                }
                        )
                }
                .frame(width: 22)
                .padding(.top, 64)
            }
        }
    }

    private func distance(_ v: DragGesture.Value) -> CGFloat {
        max(0, (direction == .rightToLeft ? -1 : 1) * v.translation.width)
    }
}

extension View {
    func edgeSwipeBack(enabled: Bool, onChange: @escaping (CGFloat) -> Void, onEnd: @escaping (Bool) -> Void) -> some View {
        modifier(EdgeSwipeBack(enabled: enabled, onChange: onChange, onEnd: onEnd))
    }
}
