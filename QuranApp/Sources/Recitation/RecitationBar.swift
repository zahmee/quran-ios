import SwiftUI

/// Floating drawer on the right edge: a small handle that opens into the controls (spec 03 §A10).
struct RecitationBar: View {
    @Bindable var rec: RecitationController
    let surahName: (Int) -> String
    let openRepeat: () -> Void
    let openReciters: () -> Void

    @Environment(\.appColors) private var colors
    @State private var open = true
    @State private var touchToken = 0
    @State private var dragPos: Double?
    @State private var pulse = false

    var body: some View {
        GeometryReader { geo in
            let H = geo.size.height
            let travel = max(H - 40, 1)
            let pos = min(max(dragPos ?? rec.handlePos, 0), 1)
            let y = pos * travel + 20
            let panelW = min(geo.size.width - 8, 440)
            HStack(spacing: 0) {
                if open {
                    panel.frame(width: panelW - 30)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
                handle
            }
            .background(open ? AnyShapeStyle(colors.surface) : AnyShapeStyle(.clear),
                        in: UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 18))
            .shadow(color: .black.opacity(open ? 0.2 : 0.12), radius: open ? 6 : 4)
            .position(x: geo.size.width - (open ? panelW : 30) / 2, y: min(max(y, 60), H - 60))
            .environment(\.layoutDirection, .leftToRight)
            .animation(.easeOut(duration: 0.26), value: open)
        }
        .onChange(of: rec.startCount) { _, _ in show() }
        .onChange(of: rec.error) { _, e in if e != nil { open = true } }
        .task(id: touchToken) {
            guard open else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled, rec.error == nil, !rec.mobileDataPrompt { open = false }
        }
        .onAppear { show() }
    }

    private func show() {
        open = true
        touchToken += 1
    }

    private func touched() { touchToken += 1 }

    // MARK: Handle

    private var handle: some View {
        let a = min(max(Double(rec.handleOpacity) / 100, 0.25), 1)
        return Button {
            if open { open = false } else { show() }
        } label: {
            handleIcon
                .frame(width: 30, height: 40)
                .background(open ? AnyShapeStyle(.clear) : AnyShapeStyle(colors.primary.opacity(a)),
                            in: UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(open ? "طيّ شريط التلاوة" : "فتح شريط التلاوة")
        .gesture(DragGesture(minimumDistance: 6)
            .onChanged { v in
                dragPos = min(max(rec.handlePos + v.translation.height / 600, 0), 1)
            }
            .onEnded { _ in
                if let d = dragPos { rec.handlePos = d }
                dragPos = nil
            })
    }

    @ViewBuilder
    private var handleIcon: some View {
        let tint = open ? colors.primary : colors.onPrimary
        if rec.error != nil {
            Image(systemName: "exclamationmark.circle").foregroundStyle(open ? colors.error : colors.onPrimary)
        } else if rec.buffering {
            ProgressView().controlSize(.mini).tint(tint)
        } else if rec.isPlaying {
            Image(systemName: "waveform").foregroundStyle(tint)
                .opacity(pulse ? 0.55 : 1)
                .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever()) { pulse = true } }
        } else {
            Image(systemName: "headphones").foregroundStyle(tint)
        }
    }

    // MARK: Panel

    private var panel: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Button { touched(); rec.close() } label: {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(Brand.statusRed)
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel("إغلاق التلاوة")
                Spacer(minLength: 0)
                if let error = rec.error {
                    Text(error).font(AppFont.ui(13, .bold)).foregroundStyle(colors.error).lineLimit(2)
                        .multilineTextAlignment(.trailing)
                } else {
                    Button { touched(); openReciters() } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                            Text(rec.reciter?.name ?? "اختيار القارئ").lineLimit(1)
                            Image(systemName: "person.wave.2")
                        }
                        .font(AppFont.ui(12, .medium)).foregroundStyle(Brand.statusBlue)
                    }
                    .accessibilityLabel("تغيير القارئ")
                    if let cur = rec.current {
                        Text(" • آية \(Arabic.digits(cur.ayah))").font(AppFont.ui(13, .bold)).foregroundStyle(colors.onSurface)
                        Text(surahName(cur.surah)).font(AppFont.ui(13, .bold)).foregroundStyle(colors.primary)
                    }
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            HStack(spacing: 6) {
                Button { touched(); rec.next() } label: { control("chevron.left") }.accessibilityLabel("الآية التالية")
                Button { touched(); rec.togglePlay() } label: {
                    Group {
                        if rec.buffering && rec.error == nil { ProgressView().tint(colors.onPrimary) }
                        else { Image(systemName: rec.error != nil ? "arrow.clockwise" : rec.isPlaying ? "pause.fill" : "play.fill") }
                    }
                    .font(.system(size: 17)).foregroundStyle(colors.onPrimary)
                    .frame(width: 38, height: 38).background(colors.primary, in: Circle())
                }
                .accessibilityLabel(rec.error != nil ? "إعادة المحاولة" : rec.isPlaying ? "إيقاف مؤقت" : "تشغيل")
                Button { touched(); rec.previous() } label: { control("chevron.right") }.accessibilityLabel("الآية السابقة")
                Spacer(minLength: 0)
                Button { touched(); openRepeat() } label: {
                    chip(icon: "repeat", text: rec.repeatLabel ?? "تكرار", strong: rec.repeatLabel != nil)
                }
                .accessibilityLabel("التكرار والحفظ")
                Menu {
                    ForEach(RecitationController.speeds, id: \.self) { s in
                        Button { touched(); rec.speed = s } label: {
                            let t = RecitationController.formatSpeed(s) + (s == 1 ? " (عادية)" : "")
                            if s == rec.speed { Label(t, systemImage: "checkmark") } else { Text(t) }
                        }
                    }
                } label: {
                    chip(icon: "gauge.with.dots.needle.50percent", text: RecitationController.formatSpeed(rec.speed), strong: rec.speed != 1)
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
    }

    private func control(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 22, weight: .semibold)).foregroundStyle(colors.onSurface)
            .frame(width: 42, height: 42)
    }

    private func chip(icon: String, text: String, strong: Bool) -> some View {
        HStack(spacing: 5) {
            Text(text).font(AppFont.ui(12, strong ? .bold : .medium)).foregroundStyle(strong ? colors.primary : colors.onSurface)
            Image(systemName: icon).font(.system(size: 12)).foregroundStyle(colors.onSurfaceVariant)
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .frame(minHeight: 34)
        .background(colors.surfaceVariant.opacity(0.7), in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - Repeat sheet (spec 03 §A7)

struct RepeatSheet: View {
    let rec: RecitationController
    let start: AyahRef
    let surahName: String
    let ayahCount: Int
    let pageEnd: Int?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appColors) private var colors
    @State private var to: Int
    @State private var each: Int
    @State private var whole: Int

    init(rec: RecitationController, start: AyahRef, surahName: String, ayahCount: Int, pageEnd: Int?) {
        self.rec = rec
        self.start = start
        self.surahName = surahName
        self.ayahCount = ayahCount
        self.pageEnd = pageEnd
        _to = State(initialValue: start.ayah)
        _each = State(initialValue: rec.repeatDefaults.ayahTimes)
        _whole = State(initialValue: rec.repeatDefaults.rangeTimes)
    }

    static func times(_ n: Int, chip: Bool = true) -> String {
        switch n {
        case 1: "مرة"
        case 2: chip ? "مرتان" : "مرتين"
        case 3...10: "\(Arabic.digits(n)) مرات"
        default: "\(Arabic.digits(n)) مرة"
        }
    }

    private var plan: RepeatPlan { RepeatPlan(surah: start.surah, fromAyah: start.ayah, toAyah: to, ayahTimes: each, rangeTimes: whole) }

    private var summary: String {
        let k = to - start.ayah + 1
        let e = each == 1 ? "" : "، كل آية \(Self.times(each, chip: false))"
        let w = whole == RepeatPlan.endless ? "، ويُعاد المقطع حتى تُوقفه" : whole == 1 ? "" : "، ويُتلى المقطع كله \(Self.times(whole, chip: false))"
        return "تُتلى \(ArabicText.ayahs(k, mod100: false))\(e)\(w)."
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("التكرار والحفظ").font(AppFont.ui(18, .bold))
                    Text("سورة \(surahName)، من الآية \(Arabic.digits(start.ayah))").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                }
                section("إلى الآية") {
                    HStack(spacing: 16) {
                        Button { to = min(to + 1, ayahCount) } label: { Image(systemName: "plus.circle.fill").font(.title2) }
                            .accessibilityLabel("آية أكثر")
                        Text(Arabic.digits(to)).font(AppFont.ui(22, .bold)).frame(minWidth: 50)
                        Button { to = max(to - 1, start.ayah) } label: { Image(systemName: "minus.circle.fill").font(.title2) }
                            .accessibilityLabel("آية أقل")
                    }
                    .foregroundStyle(colors.primary)
                    FlowLayout(spacing: 8) {
                        chip("هذه الآية", to == start.ayah) { to = start.ayah }
                        if let pageEnd, pageEnd > start.ayah { chip("نهاية الصفحة", to == pageEnd) { to = pageEnd } }
                        if ayahCount > start.ayah { chip("نهاية السورة", to == ayahCount) { to = ayahCount } }
                    }
                }
                section("تكرار كل آية") {
                    FlowLayout(spacing: 8) {
                        ForEach([1, 2, 3, 5, 7, 10, 20], id: \.self) { n in chip(Self.times(n), each == n) { each = n } }
                    }
                }
                section("تكرار المقطع كله") {
                    FlowLayout(spacing: 8) {
                        ForEach([1, 2, 3, 5, 10, 0], id: \.self) { n in
                            chip(n == 0 ? "∞ (بلا توقف)" : Self.times(n), whole == n) { whole = n }
                        }
                    }
                }
                Text(summary).font(AppFont.bodyMedium)
                let tooLong = plan.clipCount > RepeatPlan.maxClips
                if tooLong { Text(RecitationController.tooLongError).font(AppFont.bodySmall).foregroundStyle(colors.error) }
                TonalButton(title: "ابدأ", symbol: "play.fill") {
                    rec.playPlan(plan)
                    dismiss()
                }
                .disabled(tooLong)
            }
            .padding(20)
        }
        .background(colors.surface.ignoresSafeArea())
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        let inner = content()
        return VStack(alignment: .leading, spacing: 8) {
            Text(title).font(AppFont.ui(14, .semibold)).foregroundStyle(colors.onSurfaceVariant)
            inner
        }
    }

    private func chip(_ text: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(AppFont.ui(13, on ? .semibold : .regular))
                .foregroundStyle(on ? colors.primary : colors.onSurface)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(on ? colors.primary.opacity(0.14) : colors.surfaceVariant, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Reciter picker

struct ReciterPicker: View {
    let rec: RecitationController
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appColors) private var colors

    var body: some View {
        NavigationStack {
            Group {
                if rec.listLoading && rec.reciters.isEmpty {
                    ProgressView()
                } else if rec.reciters.isEmpty {
                    VStack(spacing: 12) {
                        Text(rec.error ?? "لا توجد قائمة قرّاء بعد.").foregroundStyle(colors.onSurfaceVariant)
                        Button("إعادة المحاولة") { Task { await rec.loadReciters(force: true) } }
                    }
                } else {
                    List {
                        Section {
                            ForEach(filtered) { r in
                                Button {
                                    rec.selectReciter(r)
                                    dismiss()
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(r.name).font(AppFont.ui(15, r.id == rec.reciter?.id ? .bold : .regular))
                                                .foregroundStyle(colors.onSurface)
                                            if !r.rewaya.isEmpty {
                                                Text(r.rewaya).font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                                            }
                                        }
                                        Spacer()
                                        if r.id == rec.reciter?.id {
                                            Image(systemName: "checkmark").foregroundStyle(colors.primary).accessibilityLabel("القارئ المختار")
                                        }
                                    }
                                }
                            }
                        } header: {
                            Text("القرّاء الذين تتوفر لتلاواتهم مواضع الآيات، فتتبع الصفحة التلاوة آيةً آية.")
                        }
                    }
                    .searchable(text: $query, prompt: "ابحث باسم القارئ")
                }
            }
            .navigationTitle("اختيار القارئ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } } }
        }
        .task { await rec.loadReciters() }
    }

    private var filtered: [Reciter] {
        let q = ArabicText.normalize(query.trimmingCharacters(in: .whitespaces))
        return q.isEmpty ? rec.reciters : rec.reciters.filter { ArabicText.normalize($0.name).contains(q) }
    }
}
