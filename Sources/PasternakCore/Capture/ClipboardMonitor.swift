import AppKit

public protocol PasteboardReading: AnyObject {
    var changeCount: Int { get }
    func snapshot() -> PasteboardSnapshot
}

public final class SystemPasteboardReader: PasteboardReading {
    private let pasteboard: NSPasteboard
    public init(pasteboard: NSPasteboard = .general) { self.pasteboard = pasteboard }
    public var changeCount: Int { pasteboard.changeCount }

    /// Types never read: heavy, app-private or promise-based data that is slow to render
    /// and useless to paste back elsewhere.
    static func isSkipped(_ type: String) -> Bool {
        type.hasPrefix("dyn.")
            || type.hasPrefix("com.microsoft.ole.source")
            || (type.hasPrefix("org.chromium.") && type != PBType.chromiumSourceURL)
            || type.hasPrefix("com.apple.pasteboard.promised-")
            || ["com.apple.webarchive", "Apple Web Archive pasteboard type", "com.apple.NSFilePromiseItemMetaData",
                "com.apple.notes.richtext", "com.apple.is-remote-clipboard"].contains(type)
    }

    /// Safari puts the page into a web archive; read just its main resource URL (archives are skipped otherwise).
    static func safariPage(_ item: NSPasteboardItem) -> Data? {
        guard let type = item.types.first(where: { $0.rawValue == "com.apple.webarchive" }),
              let data = item.data(forType: type), data.count < 8 * 1024 * 1024,
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let main = plist["WebMainResource"] as? [String: Any],
              let url = main["WebResourceURL"] as? String else { return nil }
        return Data(url.utf8)
    }

    public func snapshot() -> PasteboardSnapshot {
        let items = pasteboard.pasteboardItems ?? []
        let allTypes = Set(items.flatMap(\.types).map(\.rawValue))
        // Own writes and transient content are not stored: report the types only, never read the data.
        let isOwn = allTypes.contains(CaptureFilter.ownMarkerType)
        let isTransient = !allTypes.contains(CaptureFilter.concealedType)
            && !allTypes.isDisjoint(with: CaptureFilter.transientTypes)
        if isOwn || isTransient {
            return PasteboardSnapshot(items: [Dictionary(uniqueKeysWithValues: allTypes.map { ($0, Data()) })])
        }
        // Stop reading once the size limit is exceeded; the filter then rejects it as too large.
        var total = 0
        var result: [[String: Data]] = []
        for item in items {
            var dict: [String: Data] = [:]
            for type in item.types where !Self.isSkipped(type.rawValue) && total <= CaptureFilter.maxBytes {
                if let data = item.data(forType: type) {
                    dict[type.rawValue] = data
                    total += data.count
                }
            }
            if dict[PBType.chromiumSourceURL] == nil, let page = Self.safariPage(item) { dict[PBType.sourcePage] = page }
            result.append(dict)
            if total > CaptureFilter.maxBytes { break }
        }
        return PasteboardSnapshot(items: result)
    }
}

public protocol FrontmostAppProviding {
    func current() -> SourceApp
}

public struct SystemFrontmostApp: FrontmostAppProviding {
    public init() {}
    public func current() -> SourceApp {
        let app = NSWorkspace.shared.frontmostApplication
        return SourceApp(bundleID: app?.bundleIdentifier, name: app?.localizedName ?? "Unknown")
    }
}

@MainActor
public final class ClipboardMonitor {
    public var isPaused = false
    /// Called after a new copy is stored (used for the copy sound).
    public var onCapture: ((ClipItem) -> Void)?

    private let reader: PasteboardReading
    private let apps: FrontmostAppProviding
    private let store: HistoryStore
    public var filter: CaptureFilter
    private let now: () -> Date
    private var lastChange: Int
    private var timer: Timer?

    public init(reader: PasteboardReading, apps: FrontmostAppProviding, store: HistoryStore,
                filter: CaptureFilter = .init(), now: @escaping () -> Date = Date.init) {
        self.reader = reader
        self.apps = apps
        self.store = store
        self.filter = filter
        self.now = now
        lastChange = reader.changeCount  // what is already on the clipboard is not imported
    }

    public func poll() {
        let count = reader.changeCount
        guard count != lastChange else { return }
        lastChange = count
        guard !isPaused else { return }
        let source = apps.current()
        guard !filter.isIgnored(source) else { return }  // don't even read what an ignored app copied
        let snapshot = reader.snapshot()
        guard reader.changeCount == count else { return }  // changed while reading; next poll picks it up
        guard case .accept(let secret) = filter.decide(snapshot, source: source),
              var item = Classifier.classify(snapshot, source: source, now: now()) else { return }
        item.secretReason = secret
        store.add(item)
        onCapture?(item)
    }

    public func start(interval: TimeInterval = 0.5) {
        stop()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer.tolerance = interval / 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }
}
