import SwiftUI

/// About screen (spec 01 §18), with the Android-only update and Ana'a panels left out.
struct AboutScreen: View {
    let model: ReaderModel
    @Environment(\.appColors) private var colors
    @Environment(\.openURL) private var openURL

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        OverlayScreen(title: "حول التطبيق", onBack: model.close) {
            ScrollView {
                VStack(spacing: 16) {
                    identity
                    panel("questionmark.circle", "دليل الميزات",
                          "شرح كل ميزة بمقطع قصير من التطبيق نفسه: كيف تصل إليها وكيف تستعملها، وما الجديد في كل إصدار.") {
                        TonalButton(title: "افتح دليل الميزات", symbol: "arrow.up.forward.square") {
                            openURL(URL(string: "https://zahmee.github.io/quran/features/")!)
                        }
                    }
                    trust
                    panel("externaldrive", "النسخ الاحتياطي",
                          "تُحفظ قراءتك وإحصاءاتك وختماتك على جهازك وحده، فلا يستعيدها أحد عنك. احفظ نسخة قبل تغيير الجهاز أو حذف التطبيق، واسترجعها بعد التثبيت.") {
                        TonalButton(title: "النسخ الاحتياطي والاسترجاع", symbol: "arrow.triangle.2.circlepath") {
                            model.close()
                            model.open(.backup)
                        }
                    }
                    panel("checkmark.seal", "المصادر والتراخيص",
                          "مصدر كل ما يستخدمه التطبيق: صفحات المصحف والنص والتفاسير والتلاوة والخطوط والمكتبات.") {
                        TonalButton(title: "عرض المصادر والتراخيص", symbol: "doc.text") { model.open(.sources) }
                    }
                    panel("building.2", "الجهة المطوّرة",
                          "تطبيق نتلو من تطوير مؤسسة إبداع التطوير والبرمجة لتقنية المعلومات (CDIT)، مؤسسة سعودية متخصصة في تطوير البرمجيات وحلول الأعمال الرقمية من خميس مشيط.") {
                        Text("السجل التجاري: 5855353571").font(AppFont.labelLarge).foregroundStyle(colors.onSurfaceVariant)
                            .padding(.bottom, 10)
                        TonalButton(title: "زيارة موقع CDIT الرسمي", symbol: "globe") { openURL(URL(string: "https://cdit.co")!) }
                    }
                    panel("bubble.left.and.bubble.right", "تواصل معنا",
                          "نسعد باستقبال الملاحظات الفنية والاقتراحات التي تساعدنا على تحسين التطبيق.") {
                        VStack(spacing: 10) {
                            TonalButton(title: "تواصل عبر واتساب", symbol: "message") { openURL(URL(string: "https://wa.me/966502010911")!) }
                            TonalButton(title: "إرسال بريد إلكتروني", symbol: "envelope") { openURL(mailURL) }
                            TonalButton(title: "صفحة التواصل الرسمية", symbol: "link") { openURL(URL(string: "https://cdit.co/contact.html")!) }
                        }
                    }
                }
                .padding(16)
            }
        }
    }

    private var mailURL: URL {
        var c = URLComponents(string: "mailto:info@cdit.co")!
        c.queryItems = [URLQueryItem(name: "subject", value: "ملاحظات حول تطبيق نتلو")]
        return c.url!
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(systemName: "book.closed.fill").font(.system(size: 34)).foregroundStyle(colors.onPrimary)
                    .frame(width: 68, height: 68)
                    .background(colors.primary, in: RoundedRectangle(cornerRadius: 18))
                VStack(alignment: .leading, spacing: 4) {
                    Text("نتلو").font(AppFont.ui(24, .bold)).foregroundStyle(colors.onSurface)
                    Text(version.isEmpty ? "تطبيق مصحف للقراءة اليومية" : "الإصدار \(Arabic.digits(version))")
                        .font(AppFont.bodyMedium).foregroundStyle(colors.onSurfaceVariant)
                }
            }
            HStack(spacing: 8) {
                ForEach(["مجاني", "بلا إعلانات", "قراءة هادئة"], id: \.self) { chip in
                    Text(chip).font(AppFont.ui(14, .semibold)).foregroundStyle(colors.primary)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(colors.surface.opacity(0.82), in: Capsule())
                        .overlay(Capsule().stroke(colors.primary.opacity(0.12)))
                }
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 28))
        .overlay(RoundedRectangle(cornerRadius: 28).stroke(colors.primary.opacity(0.14)))
    }

    private var trust: some View {
        MushafPanel {
            MushafSectionHeader(symbol: "hand.raised", title: "الثقة والشفافية")
            ForEach(Array([
                ("gift", "مجاني بالكامل", "بلا رسوم، بلا اشتراكات، وبلا إعلانات."),
                ("lock", "خصوصيتك على جهازك", "لا يجمع التطبيق بيانات شخصية. تبقى إحصائيات القراءة وتقدّم الختمة محفوظة محلياً."),
                ("book", "مصمم للقراءة", "واجهة هادئة تركّز على صفحة المصحف وتقلّل المشتتات."),
            ].enumerated()), id: \.offset) { i, row in
                if i > 0 { MushafDivider(padding: 0) }
                HStack(alignment: .top, spacing: 12) {
                    MushafIconBadge(symbol: row.0)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.1).font(AppFont.ui(16, .semibold)).foregroundStyle(colors.onSurface)
                        Text(row.2).font(AppFont.bodyMedium).foregroundStyle(colors.onSurfaceVariant)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 12)
            }
        }
    }

    private func panel<C: View>(_ symbol: String, _ title: String, _ body: String, @ViewBuilder content: () -> C) -> some View {
        let inner = content()
        return MushafPanel {
            MushafSectionHeader(symbol: symbol, title: title, body_: body)
            Spacer().frame(height: 14)
            inner
        }
    }
}
