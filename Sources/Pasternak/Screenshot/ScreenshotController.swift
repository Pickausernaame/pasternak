import AppKit
import PasternakCore

/// ⌥⇧4 area · ⌥⇧2 window · ⌥⇧3 full screen · ⌥⇧6 scrolling window → history + clipboard + floating thumbnail.
@MainActor
final class ScreenshotController {
    enum Kind { case area, window, fullScreen, scrolling, recording }

    private let store: HistoryStore
    private let didAdd: () -> Void
    private let thumbnails = ThumbnailStack()
    private var busy = false
    private var recorder: ScreenRecorder?
    /// The last finished recording, so an agent's stop_recording still gets it if the user pressed Stop first.
    private var lastRecording: URL?
    private let indicator = RecordingIndicator()
    var isRecording: Bool { recorder != nil }

    init(store: HistoryStore, didAdd: @escaping () -> Void) {
        self.store = store
        self.didAdd = didAdd
        thumbnails.onEdit = { [weak self] capture in self?.openEditor(png: capture.png, layers: capture.layers) }
    }

    /// History card actions.
    func save(png: Data) { Capture.from(png: png)?.saveWithPanel() }

    func pin(png: Data) {
        guard let capture = Capture.from(png: png) else { return NSSound.beep() }
        PinWindow.show(capture) { [weak self] in self?.openEditor(png: $0.png, layers: $0.layers) }
    }

    /// Several image cards in one editor, side by side on a background.
    func openEditor(pngs: [Data]) {
        let images: [(CGImage, CGFloat)] = pngs.compactMap { png in
            guard let rep = NSBitmapImageRep(data: png), let image = rep.cgImage else { return nil }
            return (image, rep.size.width > 0 ? max(1, CGFloat(rep.pixelsWide) / rep.size.width) : 1)
        }
        guard !images.isEmpty else { return NSSound.beep() }
        EditorWindow.show(images: images) { [weak self] png, _ in self?.deliverEdited(png) }
    }

    /// Opens any PNG (a fresh capture or an image card) in the editor; the result is a new history item.
    /// With `layers` (a fresh window screenshot) the editor gets the bare window and its background separately.
    func openEditor(png: Data, layers: BackdropLayers? = nil) {
        guard let rep = NSBitmapImageRep(data: png), let image = rep.cgImage else { return NSSound.beep() }
        let scale = rep.size.width > 0 ? max(1, CGFloat(rep.pixelsWide) / rep.size.width) : 1
        EditorWindow.show(image: layers?.image ?? image, backdrop: layers?.backdrop, pixelsPerPoint: scale) { [weak self] png, _ in
            self?.deliverEdited(png)
        }
    }

    /// The editor's result: a new history item, also on the clipboard (the originals stay).
    private func deliverEdited(_ png: Data) {
        if let item = Screenshot.historyItem(png: png, now: Date()) {
            store.add(item)
            didAdd()
        }
        let pbItem = NSPasteboardItem()
        for (type, data) in Screenshot.pasteboardTypes(png: png) {
            pbItem.setData(data, forType: NSPasteboard.PasteboardType(type))
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([pbItem])
    }

    func start(_ kind: Kind) {
        if kind == .recording, recorder != nil { return userStopsRecording() }
        guard !busy else { return }
        busy = true
        Task {
            await run(kind)
            busy = false
        }
    }

    private func run(_ kind: Kind) async {
        guard ensurePermission() else { return }
        let previousApp = NSWorkspace.shared.frontmostApplication
        let screens = NSScreen.screens
        let displays = screens.map(DisplayInfo.init)
        let cursorIndex = displays.firstIndex { $0.frame.contains(NSEvent.mouseLocation) } ?? 0
        do {
            var images: [CGImage] = []
            for display in displays { images.append(try await ScreenCapturer.freeze(display)) }
            let result: CGImage?
            var layers: BackdropLayers?
            var index = cursorIndex
            switch kind {
            case .fullScreen:
                result = images[cursorIndex]
            case .recording:
                let overlay = SelectionOverlay(displays: displays, images: images,
                                               windows: ScreenCapturer.windowTargets(), mode: .area)
                let picked = await overlay.run()
                previousApp?.activate()
                switch picked {
                case .cancelled: break
                case .area(let rect, let i):
                    try await startRecording(rect: rect.intersection(displays[i].frame), display: displays[i], window: nil)
                case .window(let target, let i):
                    NSRunningApplication(processIdentifier: target.pid)?.activate()
                    try await startRecording(rect: target.frame, display: displays[i], window: target.id)
                }
                return
            case .area, .window, .scrolling:
                let overlay = SelectionOverlay(displays: displays, images: images,
                                               windows: ScreenCapturer.windowTargets(),
                                               mode: kind == .area ? .area : .window)
                switch await overlay.run() {
                case .cancelled:
                    result = nil
                case .area(let rect, let i) where kind == .scrolling:
                    index = i
                    previousApp?.activate()
                    result = try await ScrollCapture.run(rect.intersection(displays[i].frame), on: displays[i])
                case .area(let rect, let i):
                    index = i
                    result = images[i].cropping(to: ScreenGeometry.pixelRect(of: rect, on: displays[i].frame,
                                                                             scale: displays[i].scale))
                case .window(let target, let i) where kind == .scrolling:
                    // Bring the picked window's app forward so the scroll events reach it, then
                    // scroll-capture the window's on-screen frame (title bar/toolbar stitch as a sticky header).
                    index = i
                    NSRunningApplication(processIdentifier: target.pid)?.activate()
                    try await Task.sleep(for: .milliseconds(250))
                    result = try await ScrollCapture.run(target.frame.intersection(displays[i].frame), on: displays[i])
                case .window(let target, let i):
                    index = i
                    let window = try await ScreenCapturer.capture(window: target.id, scale: displays[i].scale)
                    let backdrop = WindowBackdrop.load(from: .standard)
                    result = backdrop.render(window, scale: displays[i].scale)
                    if backdrop.isFramed { layers = BackdropLayers(image: window, backdrop: backdrop) }
                }
            }
            previousApp?.activate()
            if let result { deliver(result, layers: layers, scale: displays[index].scale, screen: screens[index]) }
        } catch {
            previousApp?.activate()
            log.error("Screenshot failed: \(error.localizedDescription, privacy: .public)")
            NSSound.beep()
        }
    }

    private static func capture(_ image: CGImage, scale: CGFloat) -> Capture? {
        let rep = NSBitmapImageRep(cgImage: image)
        let pointSize = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        rep.size = pointSize  // 144 dpi on Retina, so apps paste it at the right size
        guard let png = rep.representation(using: .png, properties: [:]) else { return nil }
        let nsImage = NSImage(size: pointSize)
        nsImage.addRepresentation(rep)
        return Capture(png: png, image: nsImage, pointSize: pointSize)
    }

    private func deliver(_ image: CGImage, layers: BackdropLayers?, scale: CGFloat, screen: NSScreen) {
        guard var capture = Self.capture(image, scale: scale) else { return }
        capture.layers = layers
        let png = capture.png
        if let item = Screenshot.historyItem(png: png, now: Date()) {
            store.add(item)
            didAdd()
        }
        capture.writeToPasteboard()
        thumbnails.show(capture, on: screen)
    }

    // MARK: Screen recording

    private func startRecording(rect: CGRect, display: DisplayInfo, window: CGWindowID?) async throws {
        let recorder = ScreenRecorder(url: ScreenRecorder.newFileURL())
        try await recorder.start(rect: rect, display: display, window: window, hiddenApps: Prefs.ignoredBundleIDs)
        self.recorder = recorder
        lastRecording = nil
        indicator.show(around: rect) { [weak self] in self?.userStopsRecording() }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(ScreenRecorder.maxDuration))
            if self?.recorder === recorder { self?.userStopsRecording() }
        }
    }

    /// Stop button, ⌥⇧5 again, or the time limit: the file also goes to the clipboard.
    func userStopsRecording() {
        Task {
            do { _ = try await finishRecording(copy: true) } catch {
                log.error("Recording failed: \(error.localizedDescription, privacy: .public)")
                NSSound.beep()
            }
        }
    }

    private func finishRecording(copy: Bool) async throws -> URL {
        guard let recorder else { throw AIError("No recording in progress") }
        self.recorder = nil
        indicator.hide()
        let url = try await recorder.stop()
        lastRecording = url
        deliverRecording(url, copy: copy)
        return url
    }

    /// History (as a file item) + clipboard (the file, unless an agent made it) + a thumbnail with Copy / Save / GIF.
    private func deliverRecording(_ url: URL, copy: Bool) {
        let snapshot = PasteboardSnapshot(items: [[PBType.fileURL: Data(url.absoluteString.utf8)]])
        if let item = Classifier.classify(snapshot, source: Self.recordingSource, now: Date()) { store.add(item) }
        if copy { copyFileToPasteboard(url) }
        Task {
            let poster = await GIFEncoder.poster(ofVideo: url).map { NSImage(cgImage: $0, size: .zero) }
                ?? NSWorkspace.shared.icon(forFile: url.path)
            let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
            if let screen { thumbnails.showRecording(url, poster: poster, on: screen) }
        }
    }

    static let recordingSource = SourceApp(bundleID: nil, name: "Screen Recording")

    private func ensurePermission() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        if CGRequestScreenCaptureAccess() { return true }
        let alert = NSAlert()
        alert.messageText = "Pasternak needs Screen Recording access to take screenshots."
        alert.informativeText = "Turn on Pasternak in System Settings › Privacy & Security › Screen & System Audio Recording, then quit and reopen Pasternak."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
        return false
    }
}

/// MCP: agents take screenshots (only if the user allowed it) and draw on images.
extension ScreenshotController: ImageTools {
    func screenshot(app: String?) async throws -> Data {
        try checkAgentCapture()
        guard !busy else { throw AIError("A screenshot is already in progress") }
        busy = true
        defer { busy = false }
        let ignored = Prefs.ignoredBundleIDs
        let screens = NSScreen.screens
        let displays = screens.map(DisplayInfo.init)
        let image: CGImage
        let index: Int
        if let app {
            let target = try Self.frontWindow(of: app, ignored: ignored)
            index = displays.firstIndex { $0.frame.intersects(target.frame) } ?? 0
            image = try await ScreenCapturer.capture(window: target.id, scale: displays[index].scale)
        } else {
            index = displays.firstIndex { $0.frame.contains(NSEvent.mouseLocation) } ?? 0
            image = try await ScreenCapturer.freeze(displays[index], hiddenApps: ignored)
        }
        guard let capture = Self.capture(image, scale: displays[index].scale) else { throw AIError("Could not encode the screenshot") }
        thumbnails.show(capture, on: screens[index])  // the user always sees what an agent captured
        return capture.png
    }

    /// The front on-screen window of a running app, by name or bundle id; ignored apps are refused.
    private static func frontWindow(of app: String, ignored: Set<String>) throws -> WindowTarget {
        let q = app.lowercased()
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        guard let running = apps.first(where: { $0.localizedName?.lowercased() == q || $0.bundleIdentifier?.lowercased() == q })
                ?? apps.first(where: { $0.localizedName?.lowercased().contains(q) == true }) else {
            throw AIError("No running app called \(app)")
        }
        let name = running.localizedName ?? app
        if let id = running.bundleIdentifier, ignored.contains(id) {
            throw AIError("\(name) is on the user's ignored list and is never captured")
        }
        guard let target = ScreenCapturer.windowTargets().first(where: { $0.pid == running.processIdentifier }) else {
            throw AIError("\(name) has no window on screen")
        }
        return target
    }

    private func checkAgentCapture() throws {
        guard Prefs.bool(Prefs.allowAgentScreenshots) else {
            throw AIError("The user has not allowed agents to take screenshots or recordings (Pasternak Settings › AI). Ask them to turn it on, or to capture it themselves (⌥⇧4 screenshot, ⌥⇧5 recording).")
        }
        guard CGPreflightScreenCaptureAccess() else {
            throw AIError("Pasternak has no Screen Recording permission. The user can grant it in System Settings › Privacy & Security.")
        }
    }

    func startRecording(app: String?) async throws {
        try checkAgentCapture()
        guard recorder == nil, !busy else { throw AIError("A recording or screenshot is already in progress") }
        let displays = NSScreen.screens.map(DisplayInfo.init)
        if let app {
            let target = try Self.frontWindow(of: app, ignored: Prefs.ignoredBundleIDs)
            let i = displays.firstIndex { $0.frame.intersects(target.frame) } ?? 0
            try await startRecording(rect: target.frame, display: displays[i], window: target.id)
        } else {
            let i = displays.firstIndex { $0.frame.contains(NSEvent.mouseLocation) } ?? 0
            try await startRecording(rect: displays[i].frame, display: displays[i], window: nil)
        }
    }

    func stopRecording() async throws -> URL {
        if recorder == nil, let lastRecording { return lastRecording }  // the user already pressed Stop
        guard recorder != nil else { throw AIError("No recording in progress (it may have reached the 5-minute limit)") }
        return try await finishRecording(copy: false)
    }

    func annotate(png: Data, marks: [ImageMark]) throws -> Data {
        guard let rep = NSBitmapImageRep(data: png), let base = rep.cgImage else { throw AIError("Could not read the image") }
        let scale = rep.size.width > 0 ? max(1, CGFloat(rep.pixelsWide) / rep.size.width) : 1
        let width = EditorModel.widths[1] * scale
        var counter = 0
        let annotations = marks.map { m -> Annotation in
            let p = CGPoint(x: m.x, y: m.y)
            let box = CGRect(x: m.x, y: m.y, width: m.width ?? 0, height: m.height ?? 0)
            let shape: Annotation.Shape
            switch m.type {
            case .arrow: shape = .arrow(p, CGPoint(x: m.toX ?? m.x, y: m.toY ?? m.y))
            case .rect: shape = .rect(box)
            case .blur: shape = .blur(box)
            case .text: shape = .text(p, m.text ?? "")
            case .number:
                counter += 1
                shape = .number(p, m.number ?? counter)
            }
            let color = m.color.flatMap { NSColor(hex: $0) } ?? NSColor(hex: "FF3B30")!
            return Annotation(shape: shape, color: color, width: width)
        }
        guard let out = AnnotationRenderer.render(base: base, annotations) else { throw AIError("Could not draw on the image") }
        let outRep = NSBitmapImageRep(cgImage: out)
        outRep.size = rep.size
        guard let data = outRep.representation(using: .png, properties: [:]) else { throw AIError("Could not encode the image") }
        return data
    }

    func didAddImage() { didAdd() }
}
