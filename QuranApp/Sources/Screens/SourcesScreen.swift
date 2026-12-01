import SwiftUI

/// Sources & licences (spec 01 §19) — texts kept verbatim from the Android app, iOS lines adjusted.
struct SourcesScreen: View {
    let onBack: () -> Void
    @Environment(\.appColors) private var colors
    @Environment(\.openURL) private var openURL

    struct SourceLink: Hashable { let title: String; let url: String }
    struct Entry: Hashable { let title: String; let body: String; let links: [SourceLink] }
    struct SourceGroup: Hashable { let symbol: String; let title: String; let entries: [Entry] }

    private static let complex = "مجمع الملك فهد لطباعة المصحف الشريف"
    private static let center = "مركز تفسير للدراسات القرآنية"
    private static let cc = "CC\u{00A0}BY\u{00A0}4.0"
    private static let complexLink = SourceLink(title: "موقع المجمع", url: "https://qurancomplex.gov.sa/")
    private static let centerLink = SourceLink(title: "موقع مركز تفسير", url: "https://tafsir.net")
    private static let ccLink = SourceLink(title: "نص رخصة CC BY 4.0", url: "https://creativecommons.org/licenses/by/4.0/")

    static let groups: [SourceGroup] = [
        SourceGroup(symbol: "checkmark.seal", title: "المصحف", entries: [
            Entry(title: "صفحات المصحف", body: "نسخة من مصحف المدينة المنورة الصادر عن \(complex)، تُعرض صفحاته كما هي دون أي تغيير في النص أو الرسم. والحقوق للمجمع، والتطبيق مجاني لا يبيع شيئًا منها.", links: [complexLink]),
            Entry(title: "نص الآيات وتقسيمها",
                  body: "نص الآيات بالرسم العثماني المستخدم في البحث والنسخ، وأسماء السور وتقسيم الآيات، من واجهة Quran.com البرمجية (الإصدار الرابع). أما مواضع الآيات على الصفحات فأُعدّت لهذا التطبيق على صوره.",
                  links: [SourceLink(title: "موقع Quran.com", url: "https://quran.com")]),
        ]),
        SourceGroup(symbol: "book", title: "التفسير ومعاني الكلمات", entries: [
            Entry(title: "تفسير السعدي",
                  body: "«تيسير الكريم الرحمن في تفسير كلام المنان» لعبد الرحمن بن ناصر السعدي، من قاعدة بيانات \(center)، برخصة المشاع الإبداعي \(cc).\n\nوقد عُدّل: جُمعت الآيات في مقاطع، وحُذف المكرر وعلامات العمل، وصُححت أخطاء نسخ يسيرة، وعُرض نص الآيات من مصحف التطبيق، وأُظهر بعض حواشي المحقق فقط.\n\nوأُضيفت أربع تكملات من موسوعة القرآن الكريم، الإصدار 1.0.0، موسومة في مواضعها: البقرة ١٠١ و١٤٣ و١٨١، والنساء ١١٧. ومنها أيضاً تقسيم الآيات إلى مقاطع.",
                  links: [centerLink, ccLink, SourceLink(title: "موسوعة القرآن الكريم", url: "https://quranenc.com")]),
            Entry(title: "المختصر في تفسير القرآن الكريم",
                  body: "من قاعدة بيانات \(center)، برخصة المشاع الإبداعي \(cc).\n\nوقد عُدّل: أُبرزت الكلمات المفسَّرة بدل علاماتها، وأُصلحت علامات مختلة في مواضع يسيرة، ولم تُغيَّر كلماته.",
                  links: [centerLink, ccLink]),
            Entry(title: "التفسير الميسر", body: "الإصدار 3.0، من إصدارات \(complex)، بنصه دون تعديل.", links: [complexLink]),
            Entry(title: "معاني الكلمات", body: "«الميسر في غريب القرآن الكريم»، الطبعة الثانية، من إصدارات \(complex)، بنصه دون تعديل.", links: [complexLink]),
            Entry(title: "أسباب النزول",
                  body: "لمئتي آية، من قاعدة بيانات \(center)، برخصة المشاع الإبداعي \(cc). ولا تذكر القاعدة الكتاب الذي نُقلت منه.\n\nوقد عُدّل: حُذفت الوسوم وأكثر حواشي المحقق وأُبقي تخريج الأحاديث، وحُذف صفّان مكرران منسوبان إلى غير آيتهما.",
                  links: [centerLink, ccLink]),
            Entry(title: "البحث بالجذر",
                  body: "جذور كلمات القرآن مأخوذة من صرف الكلمات في قاعدة بيانات \(center)، برخصة المشاع الإبداعي \(cc).\n\nوقد عُدّل: عُدّ جذرًا ما سمّاه صرف الكلمة مادتها، فخرجت الأدوات والضمائر وفواتح السور، وقُسمت الكلمة التي يكتبها المصحف كلمة واحدة على جزأيها، وحُسبت أعداد المواضع من البيانات، وجُمعت صيغ الكلمة التي لا تختلف إلا بحرف عطف أو جر أو بأداة التعريف.",
                  links: [centerLink, ccLink]),
            Entry(title: "التجويد",
                  body: "ملاحظة لكل آية في أحكام تلاوتها، من قاعدة بيانات \(center)، برخصة المشاع الإبداعي \(cc). ولا تذكر القاعدة الكتاب الذي نُقلت منه.\n\nوقد عُدّل: وُصلت أسطر الطبعة المقطوعة وسط الجمل، وحُذفت فاصلة أو نقطتان في أول بعض الملاحظات، وجُمعت الآيات التي كررت القاعدة ملاحظتها الواحدة تحت كل منها، وصارت أرقام القوائم التي سقطت نقاطًا، وحُذفت حواشي الطبعة وعلامات سقط ما فيها، وأُعيدت علامتا التنوين في موضع، وأُصلح قوس مختلف الطرفين حول بعض الكلمات القرآنية.",
                  links: [centerLink, ccLink]),
            Entry(title: "فوائد الصفحة",
                  body: "الفوائد التي يستخلصها «المختصر في تفسير القرآن الكريم» من آيات كل صفحة من صفحات المصحف، من قاعدة بيانات \(center)، برخصة المشاع الإبداعي \(cc). ولم يُغيَّر نصها.",
                  links: [centerLink, ccLink]),
            Entry(title: "عن السورة",
                  body: "مكان نزول السورة وترتيبه، وطبقتها في الطول، وسجداتها، ومقصدها، وفصول في أسمائها ونزولها وفضائلها وعدد آياتها، وإحصاءات منها مطلعها وعدد كلماتها وحروفها، من قاعدة بيانات \(center)، برخصة المشاع الإبداعي \(cc).\n\nوقد عُدّل: حُذفت الوسوم وأكثر حواشي المحقق وأُبقي تخريج الأحاديث، وأُغلقت حواشٍ لم تُغلق في المصدر، وأُعيدت حاشيتان نقلتهما الطبعة إلى الصفحة التالية إلى موضعهما، ووُسمت سبعة فصول قُطع نصها في المصدر. وتُرك عدٌّ ثانٍ للآيات أدقّ من أن يفيد القارئ.",
                  links: [centerLink, ccLink]),
        ]),
        SourceGroup(symbol: "arrow.down.circle", title: "مكتبة التفاسير", entries: [
            Entry(title: "تفسير ابن كثير، وتفسير الطبري، وتفسير البغوي، وإعراب القرآن",
                  body: "«تفسير القرآن العظيم» لابن كثير، و«جامع البيان عن تأويل آي القرآن» للطبري، و«معالم التنزيل» للبغوي، و«إعراب القرآن الكريم»، من قاعدة بيانات \(center)، برخصة المشاع الإبداعي \(cc). لا تُضمَّن في التطبيق، بل تُنزَّل حين تطلبها من مكتبة التفاسير، من مستودع التطبيق على GitHub.\n\nوقد عُدّل: حُذفت الوسوم وعلامات العمل وأكثر حواشي المحقق، وأُبقيت التصحيحات وتخريج الأحاديث، وجُمعت الآيات التي كررت القاعدة شرحها الواحد تحت كل منها، وأُغلقت حواشٍ لم تُغلق في المصدر، ووُسمت ثمانية مواضع قُطع نصها في المصدر. وقائمة التصحيحات كاملة منشورة مع الكتب.",
                  links: [centerLink, ccLink, SourceLink(title: "قائمة التصحيحات", url: "https://github.com/zahmee/natlu-data/blob/main/CORRECTIONS.md")]),
            Entry(title: "تفسير القرطبي، وفتح القدير، والتحرير والتنوير",
                  body: "«الجامع لأحكام القرآن» للقرطبي، و«فتح القدير» للشوكاني، و«التحرير والتنوير» لمحمد الطاهر ابن عاشور، من مشروع OpenITI (الإصدار 2025.1.9) نقلًا عن موقع التفاسير altafsir.com، برخصة المشاع الإبداعي CC\u{00A0}BY-NC-SA\u{00A0}4.0: يُنسب إلى مصدره، ولا يُستعمل استعمالًا تجاريًا، وما بُني عليه يُنشر بالرخصة نفسها. والتطبيق مجاني بلا إعلانات ولا مزايا مدفوعة. تُنزَّل حين تطلبها من مكتبة التفاسير.\n\nوقد عُدّل: وُصلت أسطر الطبعة المقطوعة، وحُذفت علامات التقسيم التي يضعها المشروع، ووُضعت الآيات المقتبسة بين قوسين مع موضعها. ولا يتضمن المصدر شرح الآية ٥٦ من الأحزاب في تفسير القرطبي، فوُضعت في موضعها عبارة تبيّن ذلك.",
                  links: [SourceLink(title: "مشروع OpenITI", url: "https://doi.org/10.5281/zenodo.3082463"),
                          SourceLink(title: "نص رخصة CC BY-NC-SA 4.0", url: "https://creativecommons.org/licenses/by-nc-sa/4.0/"),
                          SourceLink(title: "موقع التفاسير", url: "https://www.altafsir.com")]),
        ]),
        SourceGroup(symbol: "headphones", title: "التلاوة", entries: [
            Entry(title: "التلاوات ومواضع الآيات فيها",
                  body: "من موقع MP3Quran، تُجلب حين تشغّلها أو تنزّلها. وحقوق التلاوات لأصحابها.",
                  links: [SourceLink(title: "موقع MP3Quran", url: "https://www.mp3quran.net")]),
        ]),
        SourceGroup(symbol: "textformat", title: "الخطوط", entries: [
            Entry(title: "IBM Plex Sans Arabic و Noto Naskh Arabic",
                  body: "خط الواجهة وخط قراءة التفسير، وكلاهما برخصة الخطوط المفتوحة SIL\u{00A0}OFL\u{00A0}1.1.",
                  links: [SourceLink(title: "نص رخصة OFL", url: "https://openfontlicense.org")]),
        ]),
        SourceGroup(symbol: "chevron.left.forwardslash.chevron.right", title: "المكتبات والخدمات", entries: [
            Entry(title: "مكتبات النظام",
                  body: "بُني التطبيق بلغة Swift وواجهة SwiftUI من Apple.",
                  links: []),
            Entry(title: "Firebase",
                  body: "حساب النسخ الاحتياطي ومزامنة القراءة بين الأجهزة، بمكتبتي Firebase Auth و Cloud Firestore من Google، برخصة Apache 2.0. ولا تُستعمل للإعلانات ولا لتتبّع القارئ.",
                  links: [SourceLink(title: "نص رخصة Apache 2.0", url: "https://www.apache.org/licenses/LICENSE-2.0")]),
            Entry(title: "التقويم الهجري", body: "تقويم أم القرى كما يوفّره نظام iOS نفسه.", links: []),
        ]),
    ]

    var body: some View {
        OverlayScreen(title: "المصادر والتراخيص", onBack: onBack) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("مصدر كل ما يستخدمه التطبيق. ولا تشمل رخصة شفرة التطبيق شيئاً من هذه المواد؛ فلكل منها شروط مصدره.")
                        .font(AppFont.bodyMedium).foregroundStyle(colors.onSurfaceVariant)
                    ForEach(Self.groups, id: \.self) { group in
                        MushafPanel {
                            MushafSectionHeader(symbol: group.symbol, title: group.title)
                            ForEach(group.entries, id: \.self) { entry in
                                MushafDivider()
                                Text(entry.title).font(AppFont.ui(14, .semibold)).foregroundStyle(colors.onSurface)
                                Text(entry.body).font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                                    .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                                FlowLinks(links: entry.links) { openURL(URL(string: $0.url)!) }
                            }
                        }
                    }
                }
                .padding(16)
            }
        }
    }
}

private struct FlowLinks: View {
    let links: [SourcesScreen.SourceLink]
    let open: (SourcesScreen.SourceLink) -> Void
    @Environment(\.appColors) private var colors

    var body: some View {
        if !links.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(links, id: \.self) { link in
                    Button { open(link) } label: {
                        HStack(spacing: 4) {
                            Text(link.title).font(AppFont.ui(13, .medium))
                            Image(systemName: "arrow.up.forward.square").font(.system(size: 12))
                        }
                        .foregroundStyle(colors.primary)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 6)
        }
    }
}
