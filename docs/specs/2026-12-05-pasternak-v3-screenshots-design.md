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
- **Pin (user changed it):** the image opens in an ordinary titled window, not always on top. Drag it by the title bar or the image; on hover a bar offers
  Copy, Save…, Edit (opens the editor, closes the pin) and Close; Esc or ⌘W closes.
- **Image cards in history (user asked):** right-click → Edit (⌘E), Save…, Open in Window (same as the thumbnail's Pin;
  not the same as ⌘P, which keeps a card in history).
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

---

# Step 2: minimal annotation editor (approved; user added background removal)
- **Opens from** the thumbnail's Edit, or ⌘E on an image card in the ribbon.
- **Tools:** Select V, Arrow A, Rectangle R, Text T, Blur B (pixelate, irreversible once exported), Number N (1, 2, 3… auto).
- **Style (user changed it):** system color picker + hex field (red FF3B30 default), 3 widths.
- **Text:** on a colored plate or plain letters (toggle shown with the Text tool or a selected text; plain gets a soft halo).
- **Blur** uses an eye-slash icon: it is for hiding private details.
- **Editing:** click an annotation with any tool to select it (arrows/rectangles are hit near their lines,
  so drawing inside a rectangle still works); drag to move; ⌫ or the trash button deletes; Esc deselects;
  color, width and text background apply to the selection; click a selected text again to edit its words; ⌘Z / ⌘⇧Z.
- **Remove Background:** Vision foreground-instance mask, gives a transparent PNG. Undoable. "No subject found" if empty.
- **Output:**
  - Save… ⌘S, Done ↩ (copies to history + clipboard and closes). No separate Copy button (user: Done already copies).
  - The result is a new history item at the top (the original stays) plus the clipboard.

# Step 3: scrolling capture (my calls, user asked to build it)
- **⌥⇧4 (user changed it to a window):** pick a window like in window mode (Space switches to an area).
  Pasternak brings that window's app forward and scrolls the content under the window's center automatically:
  - synthetic scroll-wheel events at the selection's center (uses the existing Accessibility permission);
  - captures the area after each step and stitches the frames.
- **Stitching:**
  - Rows that stay identical at the same position in consecutive frames are a sticky header/footer. They are kept once, at the top and bottom.
  - The scroll offset is the smallest shift where ≥ 95 % of overlapping content rows match.
- **Stops when:** the content no longer moves (end of page), Esc, no reliable overlap (keeps what it has), or 30 000 px height.
- **Result:** same delivery as other screenshots (history + clipboard + thumbnail).
- **Test (key risk):** synthetic tall image with a sticky header and footer, scrolled by uneven steps, stitches back to the exact original.

# Step 4: images over MCP (user asked)
- **get_image {id}:** the image item as an MCP image block (PNG, scaled to a 1568 px long side) plus its width/height.
  Image items flagged as containing a secret (by OCR) are refused.
- **take_screenshot {app?}:** the screen under the pointer, or the front window of an app (name or bundle id).
  - Off by default: Settings › AI › "Let AI agents take screenshots".
  - The usual thumbnail appears every time, so the user sees what was captured.
  - Ignored apps are never captured (refused by name, hidden from full-screen shots).
  - Goes to history only, not the clipboard.
- **annotate_image {id, marks[]}:** arrow / rect / text / blur / number, colors as hex. Coordinates are pixels of the
  picture the agent was given (scaled back to the original). Drawn with the editor's renderer, stored as a new item;
  the original stays.
