import AppKit
import Sparkle

/// Sparkle updates. Checks happen only after the user agrees (Sparkle asks on the second launch, or the
/// Settings switch); the only request is for appcast.xml, then the DMG, both signed with Pasternak's EdDSA key.
@MainActor
final class Updates: NSObject, SPUStandardUserDriverDelegate {
    private var controller: SPUStandardUpdaterController!
    /// An update found by a scheduled check while the user was busy; shown as a menu item instead of a window.
    private(set) var pendingVersion: String?

    override init() {
        super.init()
        // Only a real Pasternak.app has a feed and a key (not `swift run` or README asset renders).
        let bundled = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil
        controller = SPUStandardUpdaterController(startingUpdater: bundled, updaterDelegate: nil, userDriverDelegate: self)
    }

    var automaticallyChecks: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set { controller.updater.automaticallyChecksForUpdates = newValue }
    }

    func checkNow() {
        NSApp.activate()
        controller.checkForUpdates(nil)
    }

    // A menu-bar app has no Dock icon to badge: don't pop windows up from a background check.
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem,
                                                                         andInImmediateFocus immediateFocus: Bool) -> Bool {
        immediateFocus
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem,
                                                               state: SPUUserUpdateState) {
        let version = update.displayVersionString
        MainActor.assumeIsolated { if !handleShowingUpdate { pendingVersion = version } }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated { pendingVersion = nil }
    }
}
