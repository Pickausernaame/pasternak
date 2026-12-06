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
        CLIInstaller.home = URL(fileURLWithPath: "/Users/you")
        let store = demoStore()
        let model = PanelViewModel(store: store)
        for dark in [false, true] {
            let suffix = dark ? "dark" : "light"
            model.query = ""
            write(snapshot(hero(model), size: heroSize, dark: dark), dir, "history-\(suffix).png")
            write(snapshot(cards(store.items.filter { $0.isSecret || $0.kind == .image }), size: tile, dark: dark), dir, "secrets-\(suffix).png")
            write(snapshot(cards(store.items.filter(\.isPinned)), size: tile, dark: dark), dir, "pins-\(suffix).png")
            write(snapshot(showcase(annotated()), size: tile, dark: dark), dir, "annotate-\(suffix).png")
            write(snapshot(recording(), size: tile, dark: dark), dir, "recording-\(suffix).png")
            write(snapshot(thumbnail(), size: tile, dark: dark), dir, "screenshot-\(suffix).png")
            write(snapshot(showcase(pinnedWindow(dark: dark), clip: false), size: tile, dark: dark), dir, "pinned-window-\(suffix).png")
            write(snapshot(showcase(settingsWindow(.history, dark: dark), clip: false), size: tile, dark: dark), dir, "ignored-apps-\(suffix).png")
            write(snapshot(topOf(settingsWindow(.ai, dark: dark), width: 760), size: tile, dark: dark), dir, "mcp-\(suffix).png")
        }
        write(searchGIF(model), dir, "search.gif")
        write(agentFilterGIF(model), dir, "agent-filter.gif")
        for old in ["annotate.png", "recording.png"] { try? FileManager.default.removeItem(at: dir.appendingPathComponent(old)) }
        print("Assets written to \(dir.path)")
    }

    // MARK: Demo data

    static let heroSize = CGSize(width: 1500, height: 380)
    /// Every feature-wall picture has this size, so the README grid lines up.
    static let tile = CGSize(width: 1000, height: 640)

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
            text("GITHUB_TOKEN=\(fakeToken)", terminal, minutes: 25),
            Classifier.classify(PasteboardSnapshot(items: [[PBType.png: png(demoScreen(), scale: 1)]]),
                                source: Screenshot.source, now: now.addingTimeInterval(-12 * 60)),
            text("Groceries: oat milk, lemons, basil, sourdough", notes, minutes: 7),
            text("Repro: Sign up stays disabled after a valid email is typed", agent, minutes: 4),
            text("git switch -c feature/scrolling-capture && swift test", terminal, minutes: 2),
        ]
        for item in entries.compactMap({ $0 }) { store.add(item) }
        if let shot = store.items.first(where: { $0.kind == .image }) {
            store.setRecognizedText(id: shot.id, "Create your account Email Password Sign up")
        }
        for item in store.items where item.source.name == "Safari" || item.source.name == "Xcode" {
            store.setPinned(id: item.id, true)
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
    static func annotated() -> NSImage {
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
        return NSImage(cgImage: AnnotationRenderer.render(base: demoScreen(), marks)!, size: .zero)
    }

    static var demoScreenImage: NSImage { NSImage(cgImage: demoScreen(), size: .zero) }

    /// The gradient behind every scene, following the snapshot's light/dark appearance.
    private struct Backdrop: View {
        @Environment(\.colorScheme) private var scheme
        var body: some View { AssetRenderer.backdrop(dark: scheme == .dark) }
    }

    /// The demo screen being recorded: the red outline and the "● 0:07 Stop" pill the app shows.
    static func recording() -> some View {
        let state = RecordingIndicatorState()
        state.start = Date().addingTimeInterval(-7)
        return ZStack {
            Backdrop()
            VStack(alignment: .trailing, spacing: 10) {
                RecordingPill(state: state, stop: {}).frame(width: 132, height: 34).shadow(radius: 6, y: 2)
                Image(nsImage: demoScreenImage).resizable().aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: .black.opacity(0.25), radius: 20, y: 8)
                    .padding(3)
                    .overlay(RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(Color.red.opacity(0.85), style: StrokeStyle(lineWidth: 2.5, dash: [7, 5])))
            }
            .padding(.horizontal, 60).padding(.vertical, 24)
        }
    }

    /// Right after a screenshot: the floating thumbnail with Copy, Save, Edit, Pin, Close.
    static func thumbnail() -> some View {
        let capture = Capture.from(png: png(demoScreen(), scale: 1))!
        return ZStack(alignment: .bottomTrailing) {
            Backdrop()
            Image(nsImage: demoScreenImage).resizable().aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: .black.opacity(0.2), radius: 20, y: 8)
                .padding(40)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .opacity(0.9)
            ThumbnailView(capture: capture, imageHeight: 190, perform: { _ in })
                .frame(width: 280)
                .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
                .scaleEffect(1.5, anchor: .bottomTrailing)
                .padding(28)
        }
    }

    /// A real pinned-screenshot window, with its hover controls showing.
    static func pinnedWindow(dark: Bool) -> NSImage {
        let size = NSSize(width: 600, height: 413)
        let window = PinPanel(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Screenshot"
        window.contentView = NSHostingView(rootView: PinView(image: demoScreenImage, drag: { _ in }, perform: { _ in },
                                                             alwaysShowControls: true))
        return windowImage(window, dark: dark)
    }

    /// The real Settings window on a made-up defaults domain (ignored apps, agent switch, `/Users/you`).
    static func settingsWindow(_ pane: SettingsView.Pane, dark: Bool) -> NSImage {
        let suite = "local.pasternak.readme-assets"
        let demo = UserDefaults(suiteName: suite)!
        demo.set(["com.apple.Passwords", "com.apple.MobileSMS", "com.apple.FaceTime"], forKey: Prefs.ignoredApps)
        demo.set(true, forKey: Prefs.allowAgentScreenshots)
        defer { demo.removePersistentDomain(forName: suite) }
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        for p in SettingsView.Pane.allCases {
            let view = SettingsView(pane: p, launchAtLogin: true, setLaunchAtLogin: { _ in true },
                                    defaults: demo, cliInstalled: true).defaultAppStorage(demo)
            let host = NSHostingController(rootView: view)
            host.sizingOptions = .preferredContentSize
            let item = NSTabViewItem(viewController: host)
            item.label = p.rawValue
            item.image = NSImage(systemSymbolName: p.symbol, accessibilityDescription: p.rawValue)
            tabs.addTabViewItem(item)
        }
        tabs.selectedTabViewItemIndex = SettingsView.Pane.allCases.firstIndex(of: pane)!
        let window = NSWindow(contentViewController: tabs)
        window.title = "Pasternak Settings"
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        return windowImage(window, dark: dark)
    }

    /// A picture (or a captured window) centered on the backdrop with a shadow.
    static func showcase(_ image: NSImage, clip: Bool = true) -> some View {
        ZStack {
            Backdrop()
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: clip ? 14 : 0, style: .continuous))
                .shadow(color: .black.opacity(0.28), radius: 24, y: 10)
                .padding(36)
        }
    }

    /// The top of a tall window, large, running off the bottom of the tile.
    static func topOf(_ image: NSImage, width: CGFloat) -> some View {
        ZStack(alignment: .top) {
            Backdrop()
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                .frame(width: width)
                .shadow(color: .black.opacity(0.28), radius: 24, y: 10)
                .padding(.top, 40)
        }
        .clipped()
    }

    /// History cards close up.
    static func cards(_ items: [ClipItem]) -> some View {
        ZStack {
            Backdrop()
            HStack(spacing: 16) {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    CardView(item: item, index: i, isSelected: false)
                        .frame(width: Metrics.cardSize.width, height: Metrics.cardSize.height)
                }
            }
            .scaleEffect(2)
        }
    }

    /// The panel, zoomed so a few cards fill the tile.
    static func panel(_ model: PanelViewModel) -> some View {
        let menu = MenuActions(isPaused: { false }, togglePause: {}, clearHistory: {}, openSettings: {}, quit: {})
        return ZStack {
            Backdrop()
            RibbonView(model: model, menu: menu, onPaste: { _, _ in }, onImage: { _, _ in })
                .frame(width: 600, height: 276)
                .scaleEffect(1.6)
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

    /// The whole window, title bar and toolbar included, drawn off screen.
    static func windowImage(_ window: NSWindow, dark: Bool) -> NSImage {
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.setFrameOrigin(CGPoint(x: -20_000, y: -20_000))
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let frame = window.contentView!.superview!
        let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds)!
        frame.cacheDisplay(in: frame.bounds, to: rep)
        window.orderOut(nil)
        let image = NSImage(size: frame.bounds.size)
        image.addRepresentation(rep)
        return image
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

    /// Typing a search query into the panel (dark).
    static func searchGIF(_ model: PanelViewModel) -> Data? {
        var frames: [(CGImage?, Double)] = []
        let query = "sign"
        model.query = ""
        frames.append((snapshot(panel(model), size: tile, dark: true, scale: 1.5), 1.2))
        for i in 1...query.count {
            model.query = String(query.prefix(i))
            frames.append((snapshot(panel(model), size: tile, dark: true, scale: 1.5), i == query.count ? 2.2 : 0.18))
        }
        model.query = ""
        return gif(frames)
    }

    /// The Hide AI button hiding and showing what agents added (dark).
    static func agentFilterGIF(_ model: PanelViewModel) -> Data? {
        var frames: [(CGImage?, Double)] = []
        for hide in [false, true] {
            model.hideAgentItems = hide
            frames.append((snapshot(panel(model), size: tile, dark: true, scale: 1.5), 1.6))
        }
        model.hideAgentItems = false
        return gif(frames)
    }

    static func gif(_ frames: [(CGImage?, Double)]) -> Data? {
        let frames = frames.compactMap { f in f.0.map { ($0, f.1) } }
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
