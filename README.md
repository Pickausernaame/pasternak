<div align="center">

<img src="Resources/AppIcon-1024.png" alt="Pasternak icon" width="128">

# Pasternak

**A clipboard built for humans. Friendly with AI agents. Made for macOS.**<br>
History, search and screenshots, local and encrypted. Connect Claude Code, Codex or other agents over MCP and they can read what you copied — never your secrets.

**[pasternak.app](https://pasternak.app)** · [Download](https://pasternak.app/download?utm_source=github&utm_medium=readme)

![macOS 15+](https://img.shields.io/badge/macOS-15%2B-black?logo=apple)
![Swift 6.2](https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white)
![Dependencies](https://img.shields.io/badge/dependencies-Sparkle_only-brightgreen)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

</div>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/history-dark.png">
  <img src="docs/assets/history-light.png" alt="Pasternak's history panel: recent text, a link, code, a masked token, a screenshot and a note added by an agent" width="100%">
</picture>

## Why Pasternak

- **One app instead of three.** Clipboard history, screenshots and an annotation editor in a single native menu-bar app.
- **Your agents can see what you copied.** Claude Code, Codex and any MCP client can search your history, look at
  screenshots, draw on them and record a window: "take the error I copied a minute ago", "circle the broken button",
  "record the bug in Safari".
- **Secrets stay secret.** Tokens and passwords are detected and masked. Agents never get their values,
  and the history never leaves your Mac.

## Features

<table>
<tr>
<td width="50%" valign="top">
<img src="docs/assets/search.gif" alt="Typing “sign” finds a screenshot by the text in it, an agent's note and an email" width="100%">
<br><b>Search everything</b><br><sub>Fuzzy search over text, links, files and the words inside screenshots.</sub>
</td>
<td width="50%" valign="top">
<img src="docs/assets/agent-filter.gif" alt="The Hide AI slop button hides the card an AI agent added" width="100%">
<br><b>Know what agents added</b><br><sub>Items show the agent and session (“Codex #1a2b”); one click hides them.</sub>
</td>
</tr>
<tr>
<td valign="top">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/secrets-dark.png">
  <img src="docs/assets/secrets-light.png" alt="A screenshot card and a GitHub token shown masked" width="100%">
</picture>
<br><b>Secrets masked</b><br><sub>API keys and tokens are recognized and hidden, agents never get them, and the clipboard forgets them after one paste.</sub>
</td>
<td valign="top">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/pins-dark.png">
  <img src="docs/assets/pins-light.png" alt="Two history cards with a pin" width="100%">
</picture>
<br><b>Pins</b><br><sub>Pinned items stay forever; limits and cleanup never touch them.</sub>
</td>
</tr>
<tr>
<td valign="top">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/screenshot-dark.png">
  <img src="docs/assets/screenshot-light.png" alt="A floating screenshot thumbnail with Copy, Save, Edit, Pin and Close" width="100%">
</picture>
<br><b>Any screenshot</b><br><sub>Area, window, full screen or scrolling; then copy, save, edit or drag the thumbnail.</sub>
</td>
<td valign="top">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/annotate-dark.png">
  <img src="docs/assets/annotate-light.png" alt="A sign-up form with a pixelated email, a box and arrow on the button, and numbered steps" width="100%">
</picture>
<br><b>Annotate</b><br><sub>Arrows, boxes, text, numbered steps and pixelation, on a background if you like. Agents can draw too.</sub>
</td>
</tr>
<tr>
<td valign="top">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/recording-dark.png">
  <img src="docs/assets/recording-light.png" alt="A window being recorded: a red dashed outline and a “0:07 Stop” pill" width="100%">
</picture>
<br><b>Screen recording</b><br><sub>An area or one window to MP4, GIF in one click. Agents can record to show a bug.</sub>
</td>
<td valign="top">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/pinned-window-dark.png">
  <img src="docs/assets/pinned-window-light.png" alt="A screenshot open in its own window with Copy, Save, Edit and Close" width="100%">
</picture>
<br><b>Pinned windows</b><br><sub>Keep a screenshot open next to your work.</sub>
</td>
</tr>
<tr>
<td valign="top">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/ignored-apps-dark.png">
  <img src="docs/assets/ignored-apps-light.png" alt="Settings with Passwords, Messages and FaceTime as ignored apps" width="100%">
</picture>
<br><b>Ignored apps</b><br><sub>Nothing copied in apps you choose is stored, and agents can't capture them.</sub>
</td>
<td valign="top">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/mcp-dark.png">
  <img src="docs/assets/mcp-light.png" alt="Settings › AI with ready-to-copy commands for Claude Code, Codex and other clients" width="100%">
</picture>
<br><b>MCP for agents</b><br><sub>One command for Claude Code, Codex or any MCP client; screenshots and recordings stay opt-in.</sub>
</td>
</tr>
</table>

<table>
<tr>
<td width="33%" valign="top"><b>Paste anywhere</b><br><sub>⌘⇧V, type, Return pastes into the app you were in. ⇧Return pastes plain text. Drag a card up to keep it first; change shortcuts in Settings › Shortcuts.</sub></td>
<td width="33%" valign="top"><b>Encrypted and local</b><br><sub>AES-GCM on disk, key in your Keychain. No cloud, no telemetry; the network only for opt-in update checks.</sub></td>
<td width="33%" valign="top"><b>Secrets in scripts</b><br><sub><code>$(pasternak get &lt;id&gt;)</code> puts a secret into a command without showing it, optionally after Touch ID.</sub></td>
</tr>
</table>

## Install

Pasternak needs **macOS 15 Sequoia or later** on Apple silicon. On macOS 26 the panel uses Liquid Glass.

### Download

Download `Pasternak-<version>.dmg` from [Releases](../../releases), open it and drag Pasternak to Applications.
Pasternak is signed with a Developer ID and notarized by Apple, so it opens like any other app.

### Build from source

Requires Xcode 26.

```bash
git clone https://github.com/Pickausernaame/pasternak.git
cd pasternak
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer scripts/bundle.sh
```

This builds `Pasternak.app`, installs it to `/Applications` and links the `pasternak` command to `~/.local/bin`.
Pass `--no-install` to only build into `build/`.

## Permissions

| Permission | Why | Without it |
|---|---|---|
| Accessibility | Pasting into the app you were in (sends ⌘V); scrolling a window during scrolling capture | Items are copied to the clipboard and you paste yourself |
| Screen & System Audio Recording | Screenshots and screen recording (no audio is recorded) | Screenshots and recording are unavailable |
| Keychain | Stores the key that encrypts your history | Pasternak can't open the history |

Unsigned builds are a new app to macOS every time they change, so after an update macOS asks for these again.

## Usage

| Shortcut | Action |
|---|---|
| ⌘⇧V | Open history |
| ⌥⇧4 | Screenshot of an area (Space switches to a window), as ⌘⇧4 in macOS |
| ⌥⇧3 | Screenshot of the full screen, as ⌘⇧3 |
| ⌥⇧2 | Screenshot of a window, centered on a background you pick in Settings › Screenshots |
| ⌥⇧6 | Scrolling screenshot of a window |
| ⌥⇧5 | Record an area or a window to MP4; press again or click Stop to finish |

These are the defaults; change or turn off any of them in **Settings › Shortcuts**.

In the history panel:

| Key | Action |
|---|---|
| Type | Search |
| Hide AI slop (next to search) | Hide or show items added by AI agents; appears once an agent has added something |
| ← → | Move between items |
| Return / ⇧Return | Paste / paste as plain text |
| ⌘1…⌘9 | Paste item 1…9 |
| ⌘P | Pin or unpin |
| ⌘S | Mark or unmark as secret |
| ⌘E | Edit an image (several picked images open together) |
| ⌘⌫ | Delete |
| Click / double-click an item | Select / paste |
| Drag an item up | Move it to the front |
| ⇧-click / ⇧← ⇧→ | Pick several items; Return pastes them in that order (texts as one block, images one by one) |
| Right-click an item | Pin or Unpin; for images also Edit, Save…, Open in Window |

After a screenshot, a thumbnail appears in the corner: copy, save, edit, open in a window, or drag it into any app.
After a recording, the thumbnail plays it, copies or saves the MP4, or converts it to a GIF.

**Settings › Stats** shows how much you copy and paste (last 7 days, 30 days, 90 days or a year), the apps you copy from and paste
into most, and the most common "from → to" pairs. Only counts are kept, never contents. You choose how long
(30 days to forever) or turn it off.

## MCP server

Install the command-line tool from **Settings › AI** (or let `scripts/bundle.sh` do it), then add the server to your client:

```bash
claude mcp add pasternak -- ~/.local/bin/pasternak mcp
```

<details>
<summary>Codex and other clients</summary>

```bash
codex mcp add pasternak -- ~/.local/bin/pasternak mcp
```

Any client that takes an `mcpServers` JSON:

```json
{
  "mcpServers": {
    "pasternak": { "command": "/Users/you/.local/bin/pasternak", "args": ["mcp"] }
  }
}
```

Settings › AI shows these commands with your real path, ready to copy.
</details>

| Tool | What it does |
|---|---|
| `list_recent` | Latest history items |
| `search` | Search by text, link, file name or source app |
| `get_item` | One item in full |
| `add_text` | Put text on the clipboard and into history (its source shows the agent, session and an optional label, e.g. "Codex #1a2b · reviewer") |
| `get_image` | An image item as a picture the agent can look at |
| `annotate_image` | Draw arrows, boxes, text, numbers or pixelation; saved as a new item |
| `take_screenshot` | Full screen or one app's window. **Off by default**: turn on in Settings › AI |
| `usage_stats` | Copies and pastes per day, top apps and "from → to" pairs (counts only). Off when you turn statistics off |
| `start_recording` / `stop_recording` | Record the screen or one app's window (`"app": "Safari"`) to MP4 + GIF; the agent gets 4 stills to check it. Same switch as screenshots; you see a red outline and a Stop button |

**Secrets are never returned.** Agents see a mask and a `$(pasternak get <id>)` substitution they can put in a shell
command, so the value goes straight from Pasternak to the command. `pasternak get` can require Touch ID.
Images whose text contains a secret are not shared. When an agent takes a screenshot or records, you always see it (a thumbnail, or a red outline with a Stop button),
and apps on your ignored list are never captured.

### Agent skill

[`skills/pasternak`](skills/pasternak/SKILL.md) teaches Claude Code when and how to use these tools:
finding "what I just copied", using secrets without seeing them, and annotating precisely. Install it with:

```bash
mkdir -p ~/.claude/skills && cp -R skills/pasternak ~/.claude/skills/
```

## Privacy and security

- Everything lives in `~/Library/Application Support/Pasternak/`, encrypted with AES-GCM.
  The key is in your login Keychain and never leaves your Mac.
- Pasternak makes one kind of network request, and only if you allow it: once a day it checks for a new version
  (Sparkle asks on the second launch; **Settings › General › Updates** turns it off). It downloads
  `appcast.xml` from [pasternak.app](https://pasternak.app) (served by Cloudflare) and, when you choose to update, the signed DMG from
  GitHub Releases. Nothing about you or your clipboard is sent; those servers see your IP address.
  No cloud sync, no analytics.
- OCR and background removal run on device (Apple Vision).
- Copies that password managers mark as concealed are stored as secrets, masked everywhere.
- A secret survives one paste: after ⌘V Pasternak empties the clipboard. It stays in history, masked,
  so you can paste it again from there. **Settings › Secrets** can instead take recognized keys and tokens
  off the clipboard the moment you copy them (paste them from Pasternak), or leave the clipboard alone.
  Add any app to **Settings › History › Ignored Apps** to never store what you copy there.
- Usage statistics are counts per day and app, encrypted like the history; turn them off in **Settings › Stats**.
- The MCP server talks to the app over a Unix socket that only your user can open.

Found a security issue? Please use [private vulnerability reporting](../../security/advisories/new) instead of a public issue.

## FAQ

**Why macOS 15 or later?** Screen recording and parts of the UI use ScreenCaptureKit and SwiftUI APIs that macOS 14 doesn't have, and it's a one-person project.

**How do I delete everything?** Quit Pasternak, delete `~/Library/Application Support/Pasternak/`
and the `local.pasternak.app` item in Keychain Access.

## Contributing

Issues and pull requests are welcome. For anything bigger than a fix, open an issue first.
Coding agents: start with [AGENTS.md](AGENTS.md).

```bash
swift build
swift test
```

## License

[MIT](LICENSE). Secret detection rules are derived from [gitleaks](https://github.com/gitleaks/gitleaks) (MIT);
see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
