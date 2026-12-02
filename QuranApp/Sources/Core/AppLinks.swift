import Foundation

/// Web addresses the app points people to that exist only once the iOS release does. Each is nil
/// until then, and what would show it stays hidden: a link that opens nothing, or one that leads to
/// the Android edition, is worse than none.
enum AppLinks {
    /// The app's App Store page, added to shared captions: `https://apps.apple.com/app/id<number>`,
    /// with the number App Store Connect gives the app.
    static let appStore: String? = nil

    /// The feature guide. The published one (zahmee.github.io/quran/features/) is the Android
    /// edition's: it links to Google Play and its clips are of the Android app, which App Review
    /// does not accept from an iOS app. Set this to the iOS guide's address once there is one.
    static let featureGuide: URL? = nil
}
