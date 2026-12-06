#if DEBUG
import AppKit
import ImageIO
import PasternakCore
import SwiftUI
import UniformTypeIdentifiers

/// Debug-only: `Pasternak --render-assets <dir>` draws the real views with made-up history into README images.
/// Nothing from the user's own history, clipboard or screen is used.
@MainActor
enum AssetRenderer {
    static func run(to path: String) {
        let dir = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        panelUsesGlass = false
        let store = demoStore()
        let model = PanelViewModel(store: store)
        for dark in [false, true] {
            model.query = ""
            write(snapshot(hero(model), size: heroSize, dark: dark), dir, "history-\(dark ? "dark" : "light").png")
        }
        write(snapshot(showcase(annotated()), size: CGSize(width: 1100, height: 780), dark: false), dir, "annotate.png")
        for dark in [false, true] {
            write(snapshot(cards(store), size: CGSize(width: 700, height: 300), dark: dark), dir, "secrets-\(dark ? "dark" : "light").png")
        }
        write(snapshot(recording(), size: CGSize(width: 1100, height: 780), dark: false), dir, "recording.png")
        write(searchGIF(model), dir, "search.gif")
        print("Assets written to \(dir.path)")
    }

    // MARK: Demo data

    static let heroSize = CGSize(width: 1500, height: 380)

    static func demoStore() -> HistoryStore {
        let store = HistoryStore(items: [], blobs: InMemoryBlobStore())
        let now = Date()
        let safari = SourceApp(bundleID: "com.apple.Safari", name: "Safari")
        let terminal = SourceApp(bundleID: "com.apple.Terminal", name: "Terminal")
        let notes = SourceApp(bundleID: "com.apple.Notes", name: "Notes")
        let xcode = SourceApp(bundleID: "com.apple.dt.Xcode", name: "Xcode")
        let mail = SourceApp(bundleID: "com.apple.mail", name: "Mail")
        let agent = SourceApp(bundleID: nil, name: "Codex #1a2b", isAgent: true)
        func text(_ s: String, _ source: SourceApp, minutes: Double) -> ClipItem? {
            Classifier.classify(PasteboardSnapshot(items: [[PBType.plainText: Data(s.utf8)]]), source: source,
                                now: now.addingTimeInterval(-minutes * 60))
        }
        // Oldest first: the store puts each new item on top.
        let fakeToken = "ghp_" + "Zx81Qm4TfR2bLw9KcY7uNp3HdV6sJe0Ga5Xo"  // made up, has the GitHub token shape
        let entries: [ClipItem?] = [
            text("Thanks! I'll send the signed contract by Friday.", mail, minutes: 95),
            text("https://developer.apple.com/documentation/screencapturekit", safari, minutes: 60),
            text("let stitched = Stitcher.stitch(frames, maxHeight: 30_000)", xcode, minutes: 41),
            text("Repro: Sign up stays disabled after a valid email is typed", agent, minutes: 33),
            text("GITHUB_TOKEN=\(fakeToken)", terminal, minutes: 25),
            Classifier.classify(PasteboardSnapshot(items: [[PBType.png: png(demoScreen(), scale: 1)]]),
                                source: Screenshot.source, now: now.addingTimeInterval(-12 * 60)),
            text("Groceries: oat milk, lemons, basil, sourdough", notes, minutes: 7),
            text("git switch -c feature/scrolling-capture && swift test", terminal, minutes: 2),
        ]
        for item in entries.compactMap({ $0 }) { store.add(item) }
        if let shot = store.items.first(where: { $0.kind == .image }) {
            store.setRecognizedText(id: shot.id, "Create your account Email Password Sign up")
        }
        return store
    }

    /// A made-up sign-up page, used as the screenshot in history and in the editor.
    static func demoScreen() -> CGImage {
        let view = ZStack {
            LinearGradient(colors: [Color(red: 0.95, green: 0.96, blue: 0.99), Color(red: 0.88, green: 0.91, blue: 0.98)],
                           startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 18) {
                Text("Create your account").font(.system(size: 30, weight: .bold))
                field("Email", "alex.morgan@example.com")
                field("Password", "••••••••••••")
                Text("Sign up")
                    .font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(Color.gray.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
                Text("Already have an account? Log in").font(.system(size: 14)).foregroundStyle(.secondary)
            }
            .padding(36)
            .frame(width: 440)
            .background(.white, in: RoundedRectangle(cornerRadius: 18))
            .shadow(color: .black.opacity(0.12), radius: 20, y: 8)
        }
        .frame(width: 900, height: 620)
        .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        return renderer.cgImage!
    }

    private static func field(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 16)).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.gray.opacity(0.4)))
        }
    }

    // MARK: Scenes

    static func backdrop(dark: Bool) -> LinearGradient {
        dark ? LinearGradient(colors: [Color(red: 0.10, green: 0.11, blue: 0.22), Color(red: 0.27, green: 0.13, blue: 0.33)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
             : LinearGradient(colors: [Color(red: 0.80, green: 0.87, blue: 0.98), Color(red: 0.98, green: 0.85, blue: 0.86)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func hero(_ model: PanelViewModel) -> some View {
        let menu = MenuActions(isPaused: { false }, togglePause: {}, clearHistory: {}, openSettings: {}, quit: {})
        return HeroScene(model: model, menu: menu)
    }

    private struct HeroScene: View {
        let model: PanelViewModel
        let menu: MenuActions
        @Environment(\.colorScheme) private var scheme
        var body: some View {
            ZStack {
                AssetRenderer.backdrop(dark: scheme == .dark)
                RibbonView(model: model, menu: menu, onPaste: { _, _ in }, onImage: { _, _ in })
                    .frame(height: 276)
                    .padding(.horizontal, 40)
            }
        }
    }

    /// The editor's real output: the demo screen with marks burned in by `AnnotationRenderer`.
    static func annotated() -> some View {
        let red = NSColor(hex: "FF3B30")!, blue = NSColor(hex: "0A84FF")!
        let w = EditorModel.widths[1]
        let marks = [
            Annotation(shape: .blur(CGRect(x: 266, y: 238, width: 368, height: 38)), color: red, width: w),
            Annotation(shape: .rect(CGRect(x: 256, y: 370, width: 388, height: 64)), color: red, width: w),
            Annotation(shape: .arrow(CGPoint(x: 690, y: 540), CGPoint(x: 600, y: 444)), color: red, width: w),
            Annotation(shape: .text(CGPoint(x: 470, y: 548), "Button stays grey"), color: red, width: w),
            Annotation(shape: .number(CGPoint(x: 236, y: 257), 1), color: blue, width: w),
            Annotation(shape: .number(CGPoint(x: 236, y: 402), 2), color: blue, width: w),
        ]
        let image = AnnotationRenderer.render(base: demoScreen(), marks)!
        return Image(nsImage: NSImage(cgImage: image, size: .zero))
    }

    /// The demo screen being recorded: the red outline and the "● 0:07 Stop" pill the app shows.
    static func recording() -> some View {
        let state = RecordingIndicatorState()
        state.start = Date().addingTimeInterval(-7)
        let screen = Image(nsImage: NSImage(cgImage: demoScreen(), size: .zero))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 24, y: 10)
            .padding(3)
            .overlay(RoundedRectangle(cornerRadius: 4)
                .strokeBorder(Color.red.opacity(0.85), style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
        return ZStack {
            backdrop(dark: false)
            VStack(alignment: .trailing, spacing: 8) {
                RecordingPill(state: state, stop: {}).frame(width: 132, height: 34).shadow(radius: 6, y: 2)
                screen
            }
            .padding(.bottom, 40)
        }
    }

    /// A picture on the backdrop with rounded corners and a shadow, like a window.
    static func showcase(_ image: some View) -> some View {
        ZStack {
            backdrop(dark: false)
            image
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: .black.opacity(0.25), radius: 24, y: 10)
        }
    }

    /// Two cards close up: a masked token and a screenshot found by the text in it.
    static func cards(_ store: HistoryStore) -> some View {
        CardsScene(items: store.items.filter { $0.isSecret || $0.kind == .image })
    }

    private struct CardsScene: View {
        let items: [ClipItem]
        @Environment(\.colorScheme) private var scheme
        var body: some View {
            ZStack {
                AssetRenderer.backdrop(dark: scheme == .dark)
                HStack(spacing: 16) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                        CardView(item: item, index: i, isSelected: false)
                            .frame(width: Metrics.cardSize.width, height: Metrics.cardSize.height)
                    }
                }
                .scaleEffect(1.3)
            }
        }
    }

    // MARK: Output

    static func snapshot(_ view: some View, size: CGSize, dark: Bool, scale: CGFloat = 2) -> CGImage? {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        window.setFrameOrigin(CGPoint(x: -20_000, y: -20_000))  // off every screen
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        window.orderOut(nil)
        return rep.cgImage
    }

    static func png(_ image: CGImage, scale: CGFloat) -> Data {
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        return rep.representation(using: .png, properties: [:])!
    }

    static func write(_ image: CGImage?, _ dir: URL, _ name: String) {
        guard let image else { return print("failed: \(name)") }
        write(png(image, scale: 2), dir, name)
    }

    static func write(_ data: Data?, _ dir: URL, _ name: String) {
        guard let data else { return print("failed: \(name)") }
        try? data.write(to: dir.appendingPathComponent(name))
    }

    /// Typing a search query into the panel, as an animated GIF (dark).
    static func searchGIF(_ model: PanelViewModel) -> Data? {
        var frames: [(CGImage, Double)] = []
        let query = "sign"
        model.query = ""
        if let f = snapshot(hero(model), size: heroSize, dark: true, scale: 1) { frames.append((f, 1.2)) }
        for i in 1...query.count {
            model.query = String(query.prefix(i))
            if let f = snapshot(hero(model), size: heroSize, dark: true, scale: 1) { frames.append((f, i == query.count ? 2.0 : 0.18)) }
        }
        model.query = ""
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.gif.identifier as CFString, frames.count, nil) else { return nil }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for (frame, delay) in frames {
            CGImageDestinationAddImage(dest, frame, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
        }
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }
}
#endif
