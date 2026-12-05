import AppKit

signal(SIGPIPE, SIG_IGN)  // a client that hangs up must not kill the app

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
