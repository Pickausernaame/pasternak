# Changelog

## 1.1.0 — 2026-12-09

- Fixed a crash when the mouse moved or was released just as an area or window screenshot finished.
- Window screenshots (⌥⇧2) are centered on a background with even padding and a soft shadow. Choose a color,
  a gradient or your own image, padding, shadow and corner radius in Settings › Screenshots, or “None” for
  exactly the window. Before, the system shadow pushed the window off-center and turned white in some apps.
- The editor can put any image on a background (the toolbar's Background button): color, gradient or picture,
  padding, shadow, rounded corners. Move the image on it, resize it by its corners and turn it by dragging just
  outside a corner (⇧ snaps to 15°), as in Figma. A window screenshot opened from
  its thumbnail keeps the window and its background apart, so you can change or remove the background.
- In the editor, Delete (⌫ or ⌦) removes the selected mark even after you used the toolbar or moved the image.
- Pick several items in the panel with ⇧-click or ⇧←/→ (numbered in pick order). Return pastes them in that order:
  texts together, one per line, and images or files one by one. ⌘E or Edit in a card's menu opens picked images
  side by side in one editor.
- Screenshots and recordings in the panel show the macOS Screenshot icon instead of a blank square.
- ⌘V in the editor adds the picture from the clipboard; move, resize, turn or delete it like the image itself.
  Pictures stay under arrows and text, and pixelation hides them too.
- Every object in the editor (arrow, frame, text, number, pixelation, picture) stands on its own: moving, resizing
  or turning the image leaves them where they are, and they can sit on the background too. Pick several with
  ⇧-click, by dragging a rectangle over empty space, or all with ⌘A; then drag, recolor or delete them together.
- A dice next to the gradients rolls a random one (Settings › Screenshots and the editor).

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
