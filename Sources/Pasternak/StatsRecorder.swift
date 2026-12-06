import AppKit
import Observation
import PasternakCore

/// Counts copies and pastes into `UsageStats` (Settings › Stats, MCP `usage_stats`) and keeps `stats.sealed`.
@MainActor @Observable
final class StatsRecorder {
    private(set) var stats: UsageStats
    @ObservationIgnored private let file: StatsPersistence?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    /// Who put what's on the clipboard now, so a ⌘V can be counted as "source → target".
    @ObservationIgnored private var clipboard: (changeCount: Int, source: String)?

    init(file: StatsPersistence?) {
        self.file = file
        stats = file?.load() ?? UsageStats()
    }

    var isEnabled: Bool { Prefs.bool(Prefs.collectStats) }
    private var keepDays: Int? {
        let days = UserDefaults.standard.integer(forKey: Prefs.statsKeepDays)
        return days > 0 ? days : nil
    }

    static func name(of source: SourceApp) -> String { source.fromAgent ? source.agentName : source.name }

    /// Something new was copied (and stored in history).
    func copied(_ item: ClipItem) {
        clipboard = (NSPasteboard.general.changeCount, Self.name(of: item.source))
        guard isEnabled else { return }
        stats.recordCopy(from: Self.name(of: item.source))
        scheduleSave()
    }

    /// Pasternak put a history item back on the clipboard: later ⌘Vs come from its source. Not a new copy.
    func restored(_ item: ClipItem) {
        clipboard = (NSPasteboard.general.changeCount, Self.name(of: item.source))
    }

    /// ⌘V in the front app (or a paste from the panel, with the item's source).
    func pasted(source: String? = nil) {
        guard isEnabled, let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier != Bundle.main.bundleIdentifier,
              !Prefs.ignoredBundleIDs.contains(app.bundleIdentifier ?? "") else { return }
        let from = source ?? clipboard.flatMap { $0.changeCount == NSPasteboard.general.changeCount ? $0.source : nil }
        stats.recordPaste(from: from, to: app.localizedName ?? app.bundleIdentifier ?? "Unknown")
        scheduleSave()
    }

    func summary(days: Int) -> UsageSummary { stats.summary(days: days) }

    func reset() {
        stats = UsageStats()
        saveNow()
    }

    /// Applies the retention setting and writes the file.
    func saveNow() {
        saveTask?.cancel()
        stats.prune(keepingDays: keepDays)
        do { try file?.save(stats) } catch { log.error("Saving statistics failed: \(error, privacy: .public)") }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }
}
