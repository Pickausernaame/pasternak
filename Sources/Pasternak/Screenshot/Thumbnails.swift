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
            let save = NSSavePanel()
            save.nameFieldStringValue = capture.fileName
            save.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            save.allowedContentTypes = [.png]
            NSApp.activate()
            if save.runModal() == .OK, let url = save.url {
                do { try capture.png.write(to: url); close(panel) } catch { NSSound.beep() }
            }
        case .edit:
            onEdit?(capture)
            close(panel)
        case .pin:
            PinWindow.show(capture)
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

/// A screenshot floating above all windows. Drag to move; ✕ or Esc closes.
@MainActor
enum PinWindow {
    private static var windows: [NSPanel] = []

    static func show(_ capture: Capture) {
        let screen = NSScreen.main ?? NSScreen.screens[0]
        var size = capture.pointSize
        let maxSize = NSSize(width: screen.visibleFrame.width * 0.6, height: screen.visibleFrame.height * 0.6)
        let shrink = min(1, maxSize.width / max(size.width, 1), maxSize.height / max(size.height, 1))
        size = NSSize(width: size.width * shrink, height: size.height * shrink)
        let panel = PinPanel(contentRect: NSRect(origin: .zero, size: size),
                             styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentAspectRatio = size
        panel.contentView = NSHostingView(rootView: PinView(image: capture.image) { [weak panel] in
            guard let panel else { return }
            panel.orderOut(nil)
            windows.removeAll { $0 === panel }
        })
        panel.center()
        panel.orderFrontRegardless()
        windows.append(panel)
    }
}

private final class PinPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
}

private struct PinView: View {
    let image: NSImage
    let close: () -> Void
    @State private var hovering = false

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .overlay(alignment: .topTrailing) {
                if hovering {
                    Button(action: close) {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 18))
                            .symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.6))
                    }
                    .buttonStyle(.plain)
                    .padding(6)
                }
            }
            .onHover { hovering = $0 }
    }
}
