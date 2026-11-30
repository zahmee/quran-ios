import SwiftUI

/// Settings with five icon tabs (spec 01 §13).
struct SettingsScreen: View {
    let model: ReaderModel
    @State private var tab = 0
    @Environment(\.appColors) private var colors

    private static let tabs: [MushafSegmentedTabs.Tab] = [
        .init(id: 0, label: "الواجهة", symbol: "paintpalette"),
        .init(id: 1, label: "القائمة", symbol: "list.bullet"),
        .init(id: 2, label: "المعلومات", symbol: "info.circle"),
        .init(id: 3, label: "التلاوة", symbol: "headphones"),
        .init(id: 4, label: "التطبيق", symbol: "iphone"),
    ]

    var body: some View {
        OverlayScreen(title: "الإعدادات", subtitle: Self.tabs[tab].label, onBack: model.close) {
            VStack(spacing: 0) {
                MushafSegmentedTabs(tabs: Self.tabs, selection: $tab)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                ScrollView {
                    VStack(spacing: 16) {
                        switch tab {
                        case 0: InterfaceTab(store: model.store)
                        case 1: MenuTab(store: model.store)
                        case 2: InfoTab(store: model.store)
                        case 3: RecitationSettingsTab(model: model, rec: model.recitation)
                        default: AppTab(model: model)
                        }
                    }
                    .padding(16)
                }
            }
        }
    }

    private func placeholder(_ text: String) -> some View {
        MushafPanel {
            MushafSectionHeader(symbol: "headphones", title: "التلاوة", body_: text)
        }
    }
}

// MARK: - Building blocks

struct SettingsPanel<Content: View>: View {
    let symbol: String
    let title: String
    let body_: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        MushafPanel {
            MushafSectionHeader(symbol: symbol, title: title, body_: body_)
            Spacer().frame(height: 14)
            content()
        }
    }
}

struct ToggleRow: View {
    let symbol: String
    let title: String
    let body_: String
    @Binding var isOn: Bool
    @Environment(\.appColors) private var colors

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 12) {
                MushafIconBadge(symbol: symbol, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(AppFont.ui(16, .semibold)).foregroundStyle(colors.onSurface)
                    Text(body_).font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Toggle("", isOn: $isOn).labelsHidden().tint(colors.primary)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ActionRow: View {
    let symbol: String
    let title: String
    let body_: String
    let action: () -> Void
    @Environment(\.appColors) private var colors

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                MushafIconBadge(symbol: symbol, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(AppFont.ui(16, .semibold)).foregroundStyle(colors.primary)
                    Text(body_).font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.backward").font(.system(size: 13)).foregroundStyle(colors.onSurfaceVariant)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Label on one side, a pill menu on the other.
struct ChoiceRow<Value: Hashable>: View {
    let label: String
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    var color: (Value) -> Color? = { _ in nil }
    @Environment(\.appColors) private var colors

    var body: some View {
        HStack {
            Text(label).font(AppFont.ui(12, .semibold)).foregroundStyle(colors.onSurfaceVariant)
            Spacer()
            Menu {
                ForEach(options, id: \.value) { option in
                    Button {
                        selection = option.value
                    } label: {
                        if option.value == selection { Label(option.title, systemImage: "checkmark") } else { Text(option.title) }
                    }
                }
            } label: {
                let tint = color(selection) ?? colors.primary
                HStack(spacing: 6) {
                    if let c = color(selection) { Circle().fill(c).frame(width: 12, height: 12) }
                    Text(options.first { $0.value == selection }?.title ?? "")
                        .font(AppFont.ui(13, .medium)).foregroundStyle(colors.onSurface)
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(colors.onSurfaceVariant)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(tint.opacity(color(selection) == nil ? 0.10 : 0.14), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(tint.opacity(0.5), lineWidth: 1))
            }
        }
        .padding(.vertical, 6)
    }
}

enum SettingChoices {
    static let colors: [(value: String, title: String)] = [
        ("muted", "هادئ"), ("green", "أخضر"), ("red", "أحمر"), ("gold", "ذهبي"), ("blue", "أزرق"),
    ]
    static let thickness: [(value: Int, title: String)] = [
        (2, "رفيع جداً"), (4, "رفيع"), (6, "متوسط"), (9, "سميك"), (12, "عريض"),
    ]
    static let length: [(value: Int, title: String)] = [
        (24, "قصير جداً"), (40, "قصير"), (64, "متوسط"), (96, "طويل"), (140, "ممتد"),
    ]
    static let opacity: [(value: Int, title: String)] = [
        (25, "شفاف جداً"), (50, "شفاف"), (70, "متوسط"), (85, "خفيف"), (100, "معتم"),
    ].map { ($0.0, "\($0.1) (\(Arabic.percent($0.0)))") }
    static let edgeMargin: [(value: String, title: String)] = [
        ("none", "بدون"), ("auto", "تلقائي"), ("small", "صغير"), ("medium", "متوسط"), ("large", "كبير"),
    ]
}

@MainActor
private func colorRow(_ label: String, _ binding: Binding<String>, muted: Color) -> ChoiceRow<String> {
    ChoiceRow(label: label, options: SettingChoices.colors, selection: binding) { Brand.status($0, muted: muted) }
}

// MARK: - Tab 0: الواجهة

private struct InterfaceTab: View {
    @Bindable var store: ReadingStore
    @Environment(\.appColors) private var colors

    var body: some View {
        SettingsPanel(symbol: "paintpalette", title: "المظهر", body_: "لون ورق المصحف وحبره، ويتبعه لون واجهة التطبيق.") {
            ThemeGrid(selection: $store.themeId)
        }
        SettingsPanel(symbol: "book.pages", title: "تصفّح الصفحات", body_: "اتجاه تقليب صفحات المصحف.") {
            ToggleRow(symbol: "arrow.up.arrow.down", title: "تصفّح رأسي",
                      body_: "تقليب الصفحات بالسحب لأعلى وأسفل بدل اليمين واليسار.", isOn: $store.verticalPaging)
        }
        SettingsPanel(symbol: "sun.max", title: "أثناء القراءة", body_: "سلوك الشاشة ما دام المصحف مفتوحاً أمامك.") {
            ToggleRow(symbol: "lightbulb", title: "إبقاء الشاشة مضاءة",
                      body_: "منع إطفاء الشاشة وقفلها أثناء القراءة. إطفاؤه يوفّر البطارية.", isOn: $store.keepScreenOn)
        }
        SettingsPanel(symbol: "note.text", title: "علامة الملاحظات", body_: "نقطة صغيرة بجانب رقم كل آية كتبتَ عليها ملاحظة.") {
            ToggleRow(symbol: "note.text", title: "إظهار علامة الملاحظات على الآيات",
                      body_: "تُمزج العلامة بالصفحة فلا تحجب الحروف ولا التشكيل تحتها.", isOn: $store.showNoteMarks)
            if store.showNoteMarks {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("قوة العلامة").font(AppFont.ui(12, .semibold)).foregroundStyle(colors.onSurfaceVariant)
                        Spacer()
                        Text(Arabic.percent(store.noteMarkOpacity)).font(AppFont.labelLarge).foregroundStyle(colors.primary)
                    }
                    Slider(value: Binding(get: { Double(store.noteMarkOpacity) }, set: { store.noteMarkOpacity = Int($0.rounded()) }),
                           in: 10...100, step: 5)
                        .tint(colors.primary)
                }
                .padding(.top, 4)
            }
        }
        SettingsPanel(symbol: "iphone", title: "حواف الشاشة", body_: "للجوالات ذات الزوايا الدائرية أو الحواف المنحنية.") {
            Text("تُبعد النقاط الثلاث وزر الإعدادات وأطراف الصفحة عن الزاوية المنحنية قليلاً، فلا يقتطعها انحناء الشاشة.")
                .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
            ChoiceRow(label: "هامش الحواف المنحنية", options: SettingChoices.edgeMargin, selection: $store.edgeMargin)
        }
        SettingsPanel(symbol: "rectangle.topthird.inset.filled", title: "رأس الصفحة",
                      body_: "الإعدادات، عرض الصفحة، توسيع مساحة القراءة، ومعلومات الجلسة.") {
            ToggleRow(symbol: "hand.tap", title: "تكبير أزرار الرأس",
                      body_: "يزيد مساحة الضغط على زر الإعدادات وعرض الصفحة والتوسيع وقائمة المزيد.", isOn: $store.bigButtons)
            ToggleRow(symbol: "clock", title: "عرض الساعة", body_: "إظهار الوقت الحالي بجانب زر الإعدادات.", isOn: $store.showClock)
            colorRow("لون الساعة", $store.clockColor, muted: colors.onSurfaceVariant)
            ToggleRow(symbol: "timer", title: "مدة الجلسة", body_: "إظهار مدة جلسة القراءة بجانب زر الإخفاء.", isOn: $store.showSessionTimer)
            colorRow("لون مدة الجلسة", $store.sessionTimerColor, muted: colors.onSurfaceVariant)
        }
        SettingsPanel(symbol: "chevron.down.circle", title: "رقم الصفحة في توسيع مساحة القراءة",
                      body_: "رقم الصفحة بجانب الكاميرا حين يُخفى الرأس: يمينها للصفحة اليمنى ويسارها لليسرى. وإشارة اتجاه الصفحة.") {
            ToggleRow(symbol: "number", title: "عرض رقم الصفحة",
                      body_: "إظهار رقم الصفحة الحالية بجانب الكاميرا.", isOn: $store.showButtonPage)
            colorRow("لون رقم الصفحة", $store.buttonPageColor, muted: colors.onSurfaceVariant)
            ChoiceRow(label: "شفافية رقم الصفحة", options: SettingChoices.opacity, selection: $store.showHeaderButtonOpacity)
            MushafDivider(padding: 4)
            ToggleRow(symbol: "sidebar.right", title: "إشارة اتجاه الصفحة",
                      body_: "شريط صغير على حافة الشاشة في وضع ملء الشاشة: على اليمين للصفحة اليمنى، وعلى اليسار للصفحة اليسرى.",
                      isOn: $store.showPageSideIndicator)
            colorRow("لون الإشارة", $store.pageSideIndicatorColor, muted: colors.onSurfaceVariant)
            ChoiceRow(label: "سمك الإشارة", options: SettingChoices.thickness, selection: $store.pageSideIndicatorThickness)
            ChoiceRow(label: "طول الإشارة", options: SettingChoices.length, selection: $store.pageSideIndicatorLength)
            ChoiceRow(label: "شفافية الإشارة", options: SettingChoices.opacity, selection: $store.pageSideIndicatorOpacity)
        }
        SettingsPanel(symbol: "chart.line.flattrend.xyaxis", title: "أشرطة التقدم",
                      body_: "خطان رفيعان يمتلئان من اليمين: أعلى الصفحة لتقدم السورة، وأسفلها لتقدم الجزء.") {
            ToggleRow(symbol: "arrow.up.to.line", title: "شريط تقدم السورة أعلى الصفحة",
                      body_: "خط رفيع فوق الصفحة يعرض موضعك داخل السورة التي تقرؤها.", isOn: $store.showTopSurahBar)
            colorRow("لون الشريط العلوي", $store.topSurahBarColor, muted: colors.onSurfaceVariant)
            ChoiceRow(label: "سمك الشريط العلوي", options: SettingChoices.thickness, selection: $store.topSurahBarThickness)
            ChoiceRow(label: "شفافية الشريط العلوي", options: SettingChoices.opacity, selection: $store.topSurahBarOpacity)
            MushafDivider(padding: 4)
            ToggleRow(symbol: "arrow.down.to.line", title: "شريط تقدم الجزء أسفل الصفحة",
                      body_: "شريط رفيع تحت الصفحة مباشرة يعرض تقدمك في الجزء الحالي.", isOn: $store.showBottomJuzBar)
            colorRow("لون الشريط السفلي", $store.bottomJuzBarColor, muted: colors.onSurfaceVariant)
            ChoiceRow(label: "سمك الشريط السفلي", options: SettingChoices.thickness, selection: $store.bottomJuzBarThickness)
            ChoiceRow(label: "شفافية الشريط السفلي", options: SettingChoices.opacity, selection: $store.bottomJuzBarOpacity)
        }
    }
}

/// Three tiles per row: paper colour with three ink bars (spec 01 §13 tab 0).
private struct ThemeGrid: View {
    @Binding var selection: String
    @Environment(\.appColors) private var colors

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
            ForEach(ReadingPalette.all) { p in
                let on = p.id == selection
                Button { selection = p.id } label: {
                    VStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach([1.0, 1.0, 0.55], id: \.self) { w in
                                GeometryReader { g in
                                    RoundedRectangle(cornerRadius: 2).fill(p.ink.opacity(0.85))
                                        .frame(width: g.size.width * w, height: 4)
                                }
                                .frame(height: 4)
                            }
                        }
                        .padding(.horizontal, 10).padding(.vertical, 14)
                        .frame(height: 62)
                        .background(p.paper, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10)
                            .stroke(on ? colors.primary : colors.outlineVariant, lineWidth: on ? 2 : 1))
                        Text(p.label).font(AppFont.ui(12, on ? .semibold : .medium))
                            .foregroundStyle(on ? colors.primary : colors.onSurface)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Tab 1: القائمة

private struct MenuTab: View {
    @Bindable var store: ReadingStore
    @Environment(\.appColors) private var colors

    var body: some View {
        SettingsPanel(symbol: "list.bullet", title: "أزرار رأس الصفحة",
                      body_: "لكل عملية: إظهارها، ومكانها المفضّل، ولونها في الشريط. إذا ضاق الشريط بقي فيه أولاً زرّا عرض الصفحة وتوسيع القراءة ثم العلامة المرجعية، وانتقل الباقي إلى قائمة المزيد.") {
            Text("كل عملية إمّا مخفية، أو زرّاً ملوّناً في الشريط عند توفر المساحة، أو سطراً داخل قائمة النقاط الثلاث.")
                .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
            ForEach(HeaderAction.allCases) { action in
                MushafDivider(padding: 4)
                ToggleRow(symbol: action.symbol(fillOn: false), title: action.title, body_: action.body,
                          isOn: visibleBinding(action))
                if store.isVisible(action) {
                    ChoiceRow(label: "المكان",
                              options: [(true, "الشريط العلوي"), (false, "قائمة المزيد")],
                              selection: barBinding(action))
                    if store.inBar(action) {
                        colorRow("لونه في الشريط", colorBinding(action), muted: colors.onSurfaceVariant)
                    }
                }
            }
        }
    }

    private func visibleBinding(_ a: HeaderAction) -> Binding<Bool> {
        Binding(get: { store.isVisible(a) }, set: { on in
            if on { store.hiddenHeaderButtons.remove(a.rawValue) } else { store.hiddenHeaderButtons.insert(a.rawValue) }
        })
    }

    private func barBinding(_ a: HeaderAction) -> Binding<Bool> {
        Binding(get: { store.inBar(a) }, set: { on in
            if on { store.barButtons.insert(a.rawValue) } else { store.barButtons.remove(a.rawValue) }
        })
    }

    private func colorBinding(_ a: HeaderAction) -> Binding<String> {
        Binding(get: { store.color(for: a) }, set: { store.buttonColors[a.rawValue] = $0 == "muted" ? nil : $0 })
    }
}

// MARK: - Tab 2: المعلومات

private struct InfoTab: View {
    @Bindable var store: ReadingStore

    var body: some View {
        SettingsPanel(symbol: "mappin.and.ellipse", title: "موضع القراءة", body_: "بيان مؤقت عند علامة الحزب المطبوعة في المصحف.") {
            ToggleRow(symbol: "text.badge.star", title: "إظهار الجزء والحزب",
                      body_: "يظهر البيان أسفل علامة الحزب لمدة ٣ ثوانٍ، أو أسفل الصفحة إذا لم توجد علامة.",
                      isOn: $store.showReadingPosition)
        }
        SettingsPanel(symbol: "info.circle", title: "معلومات رأس الصفحة", body_: "تفاصيل السورة والجزء في السطر الهادئ أسفل الأزرار.") {
            ToggleRow(symbol: "number", title: "رقم السورة", body_: "إظهار الرقم قبل اسم السورة.", isOn: $store.showSurahNumber)
            ToggleRow(symbol: "text.word.spacing", title: "عدد آيات السورة", body_: "إظهار عدد الآيات بجانب اسم السورة.", isOn: $store.showSurahAyahCount)
            ToggleRow(symbol: "percent", title: "تقدم السورة", body_: "إظهار نسبة تقدمك داخل السورة الحالية.", isOn: $store.showSurahProgress)
            ToggleRow(symbol: "chart.pie", title: "تقدم الجزء كنسبة", body_: "إظهار نسبة التقدم في الجزء الحالي.", isOn: $store.showJuzProgressPercent)
            ToggleRow(symbol: "circle.dashed", title: "تقدم الجزء بالصفحات", body_: "إظهار رقم الصفحة داخل الجزء، مثل ٨/٢١.", isOn: $store.showJuzProgressPages)
        }
    }
}

// MARK: - Tab 4: التطبيق

private struct AppTab: View {
    let model: ReaderModel

    var body: some View {
        SettingsPanel(symbol: "arrow.down.circle", title: "المحتوى الإضافي", body_: "كتب تُنزَّل عند الطلب وتُقرأ دون اتصال.") {
            ActionRow(symbol: "books.vertical", title: "مكتبة التفاسير",
                      body_: "تفسير ابن كثير والطبري والبغوي وإعراب القرآن، في قائمة المصادر بنافذة التفسير، ويمكن تثبيت أيٍّ منها للتنقّل إليه بالسحب.") {
                model.open(.library)
            }
        }
        SettingsPanel(symbol: "info.circle", title: "معلومات التطبيق", body_: "النسخ الاحتياطي، مصدر المصحف، الخصوصية، وطرق التواصل.") {
            ActionRow(symbol: "externaldrive.badge.icloud", title: "النسخ الاحتياطي",
                      body_: "حفظ التقدم والإشارات والجلسات في حسابك السحابي أو في ملف تختار مكانه.") {
                model.open(.backup)
            }
            ActionRow(symbol: "info.circle", title: "حول التطبيق", body_: "معلومات الثقة والتواصل والإصدار.") {
                model.open(.about)
            }
            ActionRow(symbol: "checkmark.seal", title: "المصادر والتراخيص", body_: "مصدر كل ما يستخدمه التطبيق.") {
                model.open(.sources)
            }
        }
        ClearHistoryPanel(model: model)
    }
}
