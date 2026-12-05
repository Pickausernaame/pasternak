# Pasternak v3, step 1: screenshots (capture + floating thumbnail)

## Why
The user wants to drop CleanShot X (Setapp) as well. Minimal set agreed: area, window, full screen,
scrolling capture, annotations (arrows, text, blur, numbering), floating thumbnail.
This spec covers **step 1** only: capture (area, window, full screen) + floating thumbnail.
Step 2 = annotation editor (opened from the thumbnail's Edit). Step 3 = scrolling capture.

## Decisions
- **Approach B (user's choice):** own selection overlay + ScreenCaptureKit, not the system `screencapture`.
  Needed later for scrolling capture anyway. Requires the Screen Recording permission.
- **Destination (user's choice):** a screenshot goes to Pasternak history and the clipboard only.
  A file appears only on Save or when the thumbnail is dragged out.
- **Hotkeys (my call):** ⌥⇧1 area, ⌥⇧2 window, ⌥⇧3 full screen (display under the cursor).
  System ⌘⇧3/4/5 stay with macOS.
- **Area selection (my call), CleanShot-like:**
  - The screen is frozen at hotkey time: every display is captured first, and the overlay shows that image.
  - Dimmed outside the selection, with a magnifier at the cursor and the size in pixels.
  - Esc cancels; Space switches to window mode; Retina scale is kept (pixel-exact crop).
- **Window mode:** the on-screen window under the cursor is highlighted; a click captures that window alone
  (ScreenCaptureKit single-window filter, with its shadow). Pasternak's own windows are never offered.
- **Thumbnail (my call):**
  - Shown bottom-right on the screen that was captured. Several stack upwards.
  - Hides after 6 s, but stays while hovered.
  - Buttons: Copy, Save… (save panel, default `~/Desktop/Screenshot <date> at <time>.png`), Edit (disabled until step 2), Pin, Close.
  - Drag out = PNG file (written to `~/Library/Caches/Pasternak/` on drag start).
- **Pin:** the image floats above all windows in a borderless window. It can be moved, and closed with ✕ or Esc while focused.
- **History item:** source `Screenshot` (no bundle id, camera icon), kind image, OCR runs like for any image
  (secret detection on the text included). The clipboard copy carries Pasternak's own marker, so the monitor
  doesn't store it twice.
- **Permission:**
  - On first capture, `CGRequestScreenCaptureAccess`.
  - If denied, an alert points to System Settings › Privacy & Security › Screen Recording.
  - Without stable signing, the grant resets after every rebuild (same as Accessibility).

## Non-goals (this step)
Annotation and scrolling capture (later steps). Self-timer, hiding desktop icons, files saved automatically.
Not planned at all (user): screen recording / GIF, cloud upload.

## Tests (minimal, key risks only)
- Selection → pixel crop rect: points to pixels at 2× scale, AppKit (bottom-left) to image (top-left) flip,
  and a secondary display with a non-zero origin. These are the classic off-by-a-screen bugs.
- A captured screenshot lands in history as a `Screenshot` image, and the clipboard write is not captured again.
