import AppKit
import PasternakCore

/// ⌥⇧1 area · ⌥⇧2 window · ⌥⇧3 full screen · ⌥⇧4 scrolling window → history + clipboard + floating thumbnail.
@MainActor
final class ScreenshotController {
    enum Kind { case area, window, fullScreen, scrolling }

    private let store: HistoryStore
    private let didAdd: () -> Void
    private let thumbnails = ThumbnailStack()
    private var busy = false

    init(store: HistoryStore, didAdd: @escaping () -> Void) {
        self.store = store
        self.didAdd = didAdd
        thumbnails.onEdit = { [weak self] capture in self?.openEditor(png: capture.png) }
    }

    /// History card actions.
    func save(png: Data) { Capture.from(png: png)?.saveWithPanel() }

    func pin(png: Data) {
        guard let capture = Capture.from(png: png) else { return NSSound.beep() }
        PinWindow.show(capture) { [weak self] in self?.openEditor(png: $0.png) }
    }

    /// Opens any PNG (a fresh capture or an image card) in the editor; the result is a new history item.
    func openEditor(png: Data) {
        guard let rep = NSBitmapImageRep(data: png), let image = rep.cgImage else { return NSSound.beep() }
        let scale = rep.size.width > 0 ? max(1, CGFloat(rep.pixelsWide) / rep.size.width) : 1
        EditorWindow.show(image: image, pixelsPerPoint: scale) { [weak self] png, _ in
            guard let self else { return }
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
    }

    func start(_ kind: Kind) {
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
            var index = cursorIndex
            switch kind {
            case .fullScreen:
                result = images[cursorIndex]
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
                    result = try await ScreenCapturer.capture(window: target.id, scale: displays[i].scale)
                }
            }
            previousApp?.activate()
            if let result { deliver(result, scale: displays[index].scale, screen: screens[index]) }
        } catch {
            previousApp?.activate()
            log.error("Screenshot failed: \(error.localizedDescription, privacy: .public)")
            NSSound.beep()
        }
    }

    private func deliver(_ image: CGImage, scale: CGFloat, screen: NSScreen) {
        let rep = NSBitmapImageRep(cgImage: image)
        let pointSize = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        rep.size = pointSize  // 144 dpi on Retina, so apps paste it at the right size
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        let nsImage = NSImage(size: pointSize)
        nsImage.addRepresentation(rep)
        let capture = Capture(png: png, image: nsImage, pointSize: pointSize)
        if let item = Screenshot.historyItem(png: png, now: Date()) {
            store.add(item)
            didAdd()
        }
        capture.writeToPasteboard()
        thumbnails.show(capture, on: screen)
    }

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
