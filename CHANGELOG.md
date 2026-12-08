# Changelog

## 1.0.3 — 2026-12-08

- Runs on macOS 15 Sequoia and later (was macOS 26). On macOS 26 the panel keeps its Liquid Glass look;
  on macOS 15 it uses a translucent material.

## 1.0.2 — 2026-12-08

- **Custom shortcuts.** Settings › Shortcuts lets you change or turn off the shortcuts for the history
  panel and every screenshot mode. The menu shows the shortcuts you chose.
- **Drag a card up** in the panel to move it to the front of the history.
- A click selects a card right away; it used to wait for a possible double-click.
- Settings panes stop at 600 pt and scroll, so Stats no longer runs off the screen.

## 1.0.1 — 2026-12-08

- First launch explains where Pasternak lives (the menu bar) and how to open it (⌘⇧V).
- Opening Pasternak again from Applications, Spotlight or Launchpad shows the history panel.

## 1.0.0 — 2026-12-07

First public release.

- Clipboard history with fuzzy search, pins, OCR for images and an encrypted local store.
- Secret detection: values are masked in the panel and taken off the clipboard after one paste.
- Screenshots (area, window, full screen, scrolling), screen recording to MP4 or GIF, annotation editor.
- MCP server for Claude Code, Codex and other agents; secrets never reach them.
- Signed with a Developer ID, notarized, updates through Sparkle.
