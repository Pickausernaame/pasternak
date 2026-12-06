import AppKit
import PasternakCore
import SwiftUI

/// A finished screenshot: PNG bytes plus its size in points (for Retina-correct display).
struct Capture {
    let png: Data
    let image: NSImage
    let pointSize: NSSize
    let date = Date()

    var fileName: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Screenshot \(f.string(from: date)).png"
    }

    /// A capture from stored PNG bytes (history cards, editor output).
    static func from(png: Data) -> Capture? {
        guard let rep = NSBitmapImageRep(data: png) else { return nil }
        let size = rep.size.width > 0 ? rep.size : NSSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return Capture(png: png, image: image, pointSize: size)
    }

    /// Save panel (default: Desktop, "Screenshot <date> at <time>.png"). Returns true when written.
    @MainActor @discardableResult
    func saveWithPanel() -> Bool {
        let save = NSSavePanel()
        save.nameFieldStringValue = fileName
        save.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        save.allowedContentTypes = [.png]
        NSApp.activate()
        guard save.runModal() == .OK, let url = save.url else { return false }
        do { try png.write(to: url); return true } catch { NSSound.beep(); return false }
    }

    func writeToPasteboard() {
        let item = NSPasteboardItem()
        for (type, data) in Screenshot.pasteboardTypes(png: png) {
            item.setData(data, forType: NSPasteboard.PasteboardType(type))
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([item])
    }

    /// A temporary file for drag and drop.
    func temporaryFile() -> URL? {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pasternak", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(fileName)
        return (try? png.write(to: url)) != nil ? url : nil
    }
}

/// Floating thumbnails in the bottom-right corner after a capture; several stack upwards.
@MainActor
final class ThumbnailStack {
    private var panels: [NSPanel] = []
    var onEdit: ((Capture) -> Void)?
    private let width: CGFloat = 240
    private let margin: CGFloat = 16

    func show(_ capture: Capture, on screen: NSScreen) {
        let aspect = capture.pointSize.height / max(capture.pointSize.width, 1)
        let imageHeight = min(max(width * aspect, 60), 180)
        let size = NSSize(width: width, height: imageHeight + 44)
        let panel = ThumbnailPanel(contentRect: NSRect(origin: .zero, size: size),
                                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.targetScreen = screen
        let view = ThumbnailView(capture: capture, imageHeight: imageHeight) { [weak self, weak panel] action in
            guard let self, let panel else { return }
            self.handle(action, capture: capture, panel: panel)
        }
        panel.contentView = NSHostingView(rootView: view)
        panels.insert(panel, at: 0)
        layout()
        panel.orderFrontRegardless()
    }

    private func handle(_ action: ThumbnailView.Action, capture: Capture, panel: NSPanel) {
        switch action {
        case .copy:
            capture.writeToPasteboard()
            close(panel)
        case .save:
            if capture.saveWithPanel() { close(panel) }
        case .edit:
            onEdit?(capture)
            close(panel)
        case .pin:
            PinWindow.show(capture, onEdit: onEdit)
            close(panel)
        case .close, .expired:
            close(panel)
        }
    }

    private func close(_ panel: NSPanel) {
        panel.orderOut(nil)
        panels.removeAll { $0 === panel }
        layout()
    }

    private func layout() {
        var y: CGFloat? = nil
        for panel in panels {
            let screen = (panel as? ThumbnailPanel)?.targetScreen ?? NSScreen.main ?? NSScreen.screens[0]
            let visible = screen.visibleFrame
            let origin = CGPoint(x: visible.maxX - panel.frame.width - margin, y: y ?? visible.minY + margin)
            panel.setFrameOrigin(origin)
            y = origin.y + panel.frame.height + 10
        }
    }
}

private final class ThumbnailPanel: NSPanel {
    var targetScreen: NSScreen?
}

private struct ThumbnailView: View {
    enum Action { case copy, save, edit, pin, close, expired }
    let capture: Capture
    let imageHeight: CGFloat
    let perform: (Action) -> Void
    @State private var hovering = false
    @State private var lastHover = Date()

    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: capture.image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: imageHeight)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .onDrag {
                    if let url = capture.temporaryFile(), let provider = NSItemProvider(contentsOf: url) {
                        return provider
                    }
                    return NSItemProvider()
                }
                .help("Drag into any app")
            HStack(spacing: 4) {
                button("doc.on.doc", "Copy") { perform(.copy) }
                button("square.and.arrow.down", "Save…") { perform(.save) }
                button("pencil.tip.crop.circle", "Edit") { perform(.edit) }
                button("pin", "Pin on top") { perform(.pin) }
                Spacer(minLength: 0)
                button("xmark", "Close") { perform(.close) }
            }
        }
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .onHover { inside in
            hovering = inside
            lastHover = Date()
        }
        .task {
            // Hide after 6 s, but never while the pointer is over the thumbnail.
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                if !hovering, Date().timeIntervalSince(lastHover) > 6 { perform(.expired); return }
            }
        }
    }

    private func button(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 26, height: 22)
        }
        .buttonStyle(HoverButtonStyle())
        .help(help)
    }
}

/// Icon button that lights up under the pointer and dips when pressed.
struct HoverButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HoverBody(configuration: configuration)
    }

    private struct HoverBody: View {
        let configuration: ButtonStyle.Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .padding(4)
                .foregroundStyle(hovering ? Color.primary : Color.primary.opacity(0.75))
                .background(Color.primary.opacity(configuration.isPressed ? 0.22 : hovering ? 0.12 : 0),
                            in: RoundedRectangle(cornerRadius: 7))
                .scaleEffect(configuration.isPressed ? 0.92 : 1)
                .contentShape(RoundedRectangle(cornerRadius: 7))
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.12), value: hovering)
                .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
        }
    }
}

/// A screenshot in its own ordinary window (not always on top). Drag it by the title bar or the image;
/// hover for Copy, Save, Edit, Close; Esc or ⌘W closes.
@MainActor
enum PinWindow {
    private static var windows: [NSWindow] = []

    static func show(_ capture: Capture, onEdit: ((Capture) -> Void)?) {
        let screen = NSScreen.main ?? NSScreen.screens[0]
        var size = capture.pointSize
        let maxSize = NSSize(width: screen.visibleFrame.width * 0.6, height: screen.visibleFrame.height * 0.6)
        let shrink = min(1, maxSize.width / max(size.width, 1), maxSize.height / max(size.height, 1))
        size = NSSize(width: size.width * shrink, height: size.height * shrink)
        let window = PinPanel(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Screenshot"
        window.isReleasedWhenClosed = false
        window.contentAspectRatio = size
        window.contentView = NSHostingView(rootView: PinView(image: capture.image, drag: { [weak window] phase in
            window?.drag(phase)
        }, perform: { [weak window] action in
            switch action {
            case .copy: capture.writeToPasteboard()
            case .save: capture.saveWithPanel()
            case .edit: onEdit?(capture); window?.close()
            case .close: window?.close()
            }
        }))
        let id = ObjectIdentifier(window)
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated { windows.removeAll { ObjectIdentifier($0) == id } }
        }
        window.center()
        windows.append(window)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}

private final class PinPanel: NSWindow {
    private var grab: CGPoint?  // pointer offset from the window origin while dragging

    override func cancelOperation(_ sender: Any?) { close() }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "w" { close(); return true }
        return super.performKeyEquivalent(with: event)
    }

    /// SwiftUI swallows the mouse, so dragging the image moves the window by hand.
    func drag(_ ended: Bool) {
        let mouse = NSEvent.mouseLocation
        if ended { grab = nil; return }
        if grab == nil { grab = CGPoint(x: mouse.x - frame.minX, y: mouse.y - frame.minY) }
        if let grab { setFrameOrigin(CGPoint(x: mouse.x - grab.x, y: mouse.y - grab.y)) }
    }
}

private struct PinView: View {
    enum Action { case copy, save, edit, close }
    let image: NSImage
    let drag: (_ ended: Bool) -> Void
    let perform: (Action) -> Void
    @State private var hovering = false

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { _ in drag(false) }
                .onEnded { _ in drag(true) })
            .overlay(alignment: .bottom) {
                if hovering {
                    HStack(spacing: 2) {
                        button("doc.on.doc", "Copy") { perform(.copy) }
                        button("square.and.arrow.down", "Save…") { perform(.save) }
                        button("pencil.tip.crop.circle", "Edit") { perform(.edit) }
                        button("xmark", "Close") { perform(.close) }
                    }
                    .padding(3)
                    .background(.regularMaterial, in: Capsule())
                    .padding(8)
                    .transition(.opacity)
                }
            }
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
    }

    private func button(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 24, height: 20) }
            .buttonStyle(HoverButtonStyle())
            .help(help)
    }
}
