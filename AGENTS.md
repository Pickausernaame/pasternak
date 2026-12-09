# AGENTS.md

Guide for AI coding agents (Claude Code, Codex, Cursor…) working on Pasternak. Humans: see README.md.

## What this is
Pasternak is a native macOS menu-bar app: clipboard history with search, pins and OCR, secret detection
with an encrypted local store, screenshots with an annotation editor, and an MCP server so AI agents can
read the history and images. No cloud and no network beyond opt-in update checks; Sparkle is the only third-party dependency.

## Build, test, run
- Runs on macOS 15+ (Liquid Glass on 26, guarded with `#available`); building needs Xcode 26 (Swift 6.2, strict concurrency). The Command Line Tools' `swift` is too old:
  use `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` or `xcode-select -s` to Xcode.
- `swift build` / `swift test` (Swift Testing, `Tests/PasternakCoreTests`).
- `scripts/bundle.sh` builds a release `.app`, compiles the icon, ad-hoc signs it, installs to
  `/Applications/Pasternak.app` and links `~/.local/bin/pasternak` (`--no-install` to skip).
- `scripts/release.sh` builds `build/Pasternak-<version>.dmg` (drag-to-Applications window, background from
  `scripts/dmg/`), signs it with the Developer ID and notarizes it via the `pasternak` notarytool Keychain profile.
  `--publish` also creates the GitHub release and runs `scripts/deploy-site.sh`.
- `scripts/deploy-site.sh` deploys `docs/` (landing page + `appcast.xml`) to pasternak.app: a Cloudflare Worker
  configured in `site/cloudflare.config.ts` and built with Vite, via the `cf` CLI and its own login (`cf auth login`; no
  tokens in the repo). It uploads only git-tracked files and refuses anything that looks like a credential. The Worker
  (`site/src/worker.ts`) serves the files and counts `/download` and `/github` clicks (UTM tags, referring site,
  country; no cookies or IPs) in Analytics Engine; `scripts/site-stats.sh [days] [day]` prints them.
- Builds signed with the Developer ID keep their grants across rebuilds. Ad-hoc signing means macOS forgets Accessibility, Screen Recording and Keychain grants after every rebuild.

## Layout
Three SwiftPM targets (`Package.swift`):

| Target | Role |
|---|---|
| `PasternakCore` (library) | All logic that can be tested without UI: model, capture rules, storage, secrets, search, MCP. |
| `Pasternak` (app) | AppKit/SwiftUI shell: menu bar, panel, hotkeys, screenshots, editor, settings, socket server. |
| `pasternak-cli` | `pasternak mcp` (MCP over stdio) and `pasternak get <id>` (prints a value for scripts). Talks to the app over a Unix socket. |

### PasternakCore
- `Model/ClipItem.swift`: a history item (kind, representations, source app/URL, OCR text, secret flag, pin).
- `Capture/`: `ClipboardMonitor` (polls the pasteboard), `CaptureFilter` (what may be stored: ignored apps,
  concealed/transient types, Pasternak's own marker), `Classifier` (pasteboard → `ClipItem`), `TextRecognizer` (Vision OCR).
- `Secrets/`: `SecretDetector` + `SecretRules` (generated from gitleaks rules, MIT); masking for previews.
- `Storage/`: `HistoryStore` (in-memory list, limits, pins, search), `EncryptedPersistence` (AES-GCM
  `history.sealed` + `blobs/`), `KeyProvider` (256-bit key in the login Keychain), `BlobStore`, `FuzzyMatch`.
- `Panel/`: `PanelViewModel`, `PanelCommand` — keyboard-driven ribbon logic, decoupled from NSEvent; ⇧ picks several cards (`pickedIDs`, pick order).
- `Settings/Shortcuts.swift`: `Shortcut`, `ShortcutAction` (defaults), `ShortcutStore` (UserDefaults, validation, conflicts).
- `Paste/Paster.swift`: writes an item back and sends ⌘V (needs Accessibility); several items: texts joined, others one ⌘V each.
- `Paste/SecretPasteGuard.swift`: clears a secret from the system clipboard after one ⌘V (history keeps it).
- `Screenshot/`: `Screenshot` (point→pixel geometry, history item), `Stitcher` (scrolling capture),
  `WindowBackdrop` (window screenshots on a color/gradient/image background with padding, shadow, corners; settings keys).
- `Stats/UsageStats.swift`: daily copy/paste counts per app and "from → to" flows, retention, `stats.sealed`.
- `Recording/GIFEncoder.swift`: video → GIF (identical frames merged), stills and poster frames.
- `AI/`: `SocketProtocol` (`AIRequest`/`AIResponse`/`ImageMark`), `AIService` (answers requests against the
  store; `ImageTools` protocol for things only the app can do), `MCPServer` (JSON-RPC, tool list), `SocketClient`.

### Pasternak (app)
- `AppDelegate.swift`: wiring — store, monitor, panel, hotkeys (defaults ⌘⇧V panel, ⌥⇧3 full screen / ⌥⇧4 area / ⌥⇧2 window / ⌥⇧6 scrolling screenshots, digits as in macOS, ⌥⇧5 recording; user-editable via `ShortcutStore`), menu, socket.
- `PanelController.swift`, `UI/RibbonView.swift`, `UI/CardView.swift`: the history panel.
- `UI/SettingsView.swift`, `Settings.swift` (`Prefs` keys, CLI installer), `UI/StatsPane.swift` (Settings › Stats),
  `UI/ShortcutRecorder.swift` (Settings › Shortcuts), `UI/WindowBackdropSection.swift` (Settings › Screenshots; `BackdropControls` also used by the editor).
- `StatsRecorder.swift`: counts copies (capture), pastes (global ⌘V + panel paste) and saves `stats.sealed`.
- `Screenshot/`: `ScreenshotController` (capture flows + MCP `ImageTools`), `ScreenCapturer` (ScreenCaptureKit),
  `SelectionOverlay`, `ScrollCapture`, `ScreenRecorder` (MP4 via `SCRecordingOutput` + red outline/Stop pill),
  `Thumbnails` (floating thumbnail, recording thumbnail, pinned window, save panel).
- `Editor/`: `EditorModel` (objects in canvas pixels, independent of the image; multi-selection, hit testing, undo, background via `WindowBackdrop` + `Placement` (move/scale/rotate of the image), `AnnotationRenderer`), `EditorView`.
- `SocketServer.swift`: serves `AIService` on `~/Library/Application Support/Pasternak/pasternak.sock` (0600, same uid only).
- `HotKey.swift`: Carbon global hotkeys.
- `Updates.swift`: Sparkle (`SPUStandardUpdaterController`, gentle reminders for a menu-bar app). Feed and public
  EdDSA key are in `Resources/Info.plist`; the private key is in the release machine's login Keychain (account
  `pasternak`) and must be backed up (`generate_keys --account pasternak -x <file>`).

### Other
- `skills/pasternak/SKILL.md`: a Claude Code skill for *using* Pasternak's MCP tools (not for developing it).
  Update it when tools or their arguments change.
- `.agents/skills/pasternak-release/SKILL.md` (linked from `.claude/skills/`): how agents build, notarize and
  publish releases and deploy pasternak.app, with prerequisites and fixes. Read it before any release or site
  deploy; update it when `release.sh`, `deploy-site.sh` or the signing setup changes.
- `docs/assets/`: README images, rendered from the real views with made-up data:
  `swift build && .build/debug/Pasternak --render-assets docs/assets` (`AssetRenderer.swift`, debug builds only).

## Data on disk
`~/Library/Application Support/Pasternak/`: `history.sealed`, `blobs/*.sealed`, `stats.sealed`, `pasternak.sock`.
Key: Keychain generic password, service `local.pasternak.app`, account `history-key`.

## Rules that must hold
- A secret's value never reaches an AI client: MCP gets masks and a `$(pasternak get <id>)` substitution only;
  `reveal` is CLI-only and may require Touch ID. Images whose OCR found a secret are not shared either.
- Nothing leaves the machine. The one exception is Sparkle's opt-in update check (`appcast.xml` on pasternak.app, a
  Cloudflare Worker serving `docs/` via `scripts/deploy-site.sh`; DMGs on GitHub Releases, no system profiling). Do not add other network calls, analytics or cloud sync.
- Agent screenshots and recordings stay opt-in (`Prefs.allowAgentScreenshots`), are always visible to the user
  (thumbnail, red outline + Stop), and never capture ignored apps.
- Pasternak marks its own pasteboard writes (`CaptureFilter.ownMarkerType`) so they aren't stored twice.
- Logic goes in `PasternakCore` with a test; the app target stays a thin shell. Keep tests few and meaningful.
- Swift 6 strict concurrency: UI and the store are `@MainActor`; capture runs off the main actor.
