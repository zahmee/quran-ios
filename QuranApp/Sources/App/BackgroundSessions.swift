import UIKit

/// Wakes for background downloads (tafsir packs and recitation) that finished while the app was
/// closed: recreates the session so its delegate runs, then tells the system when it is done.
enum BackgroundSessions {
    @MainActor private static var handlers: [String: () -> Void] = [:]

    @MainActor
    static func handle(_ identifier: String, completion: @escaping () -> Void) {
        handlers[identifier] = completion
        switch identifier {
        case PackStore.sessionId: _ = PackStore.shared
        case RecitationDownloads.sessionId: _ = RecitationDownloads.shared
        default: completion()
        }
    }

    @MainActor
    static func finish(_ identifier: String?) {
        guard let identifier, let handler = handlers.removeValue(forKey: identifier) else { return }
        handler()
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        MainActor.assumeIsolated { BackgroundSessions.handle(identifier, completion: completionHandler) }
    }
}

/// Runs `work` with extra time from iOS, so it can finish after the app leaves the screen.
enum BackgroundTime {
    private final class Token: @unchecked Sendable {
        var id = UIBackgroundTaskIdentifier.invalid
    }

    @MainActor
    static func run(_ work: @escaping @MainActor () async -> Void) {
        let app = UIApplication.shared
        let token = Token()
        token.id = app.beginBackgroundTask {
            app.endBackgroundTask(token.id)
            token.id = .invalid
        }
        Task { @MainActor in
            await work()
            if token.id != .invalid { app.endBackgroundTask(token.id) }
        }
    }
}
