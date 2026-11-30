import SwiftUI

@main
struct QuranApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model: ReaderModel

    init() {
        CloudService.configure()
        CloudService.registerBackgroundTask()
        _model = State(initialValue: ReaderModel(store: ReadingStore()))
    }

    var body: some Scene {
        WindowGroup {
            let palette = model.store.palette
            ReaderScreen(model: model)
                .environment(\.palette, palette)
                .environment(\.appColors, AppColors.for(palette))
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "ar"))
                .font(AppFont.bodyMedium)
                .tint(AppColors.for(palette).primary)
                .preferredColorScheme(palette.dark ? .dark : .light)
        }
    }
}
