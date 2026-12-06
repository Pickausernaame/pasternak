import AppKit

signal(SIGPIPE, SIG_IGN)  // a client that hangs up must not kill the app

let app = NSApplication.shared
#if DEBUG
if let i = CommandLine.arguments.firstIndex(of: "--render-assets"), i + 1 < CommandLine.arguments.count {
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated { AssetRenderer.run(to: CommandLine.arguments[i + 1]) }
    exit(0)
}
#endif
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
