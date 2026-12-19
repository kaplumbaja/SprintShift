# 2. How it works

[← 1. Design](01-design.md) · Next: [3. Changes inside SprintShift →](03-changes-inside-sprintshift.md)

## Why a native helper

Chrome alone can't do this:
- Its only floating window, Document Picture-in-Picture, stays behind other apps' macOS full-screen Spaces.
- That window is opaque and has a title bar.
- It can't take clicks without activating Chrome.
- A web page gets no shortcuts while another app is in front.

So the bar is a small native macOS app, the **SprintShift Overlay** helper.

SprintShift itself stays the web page in Chrome, and keeps:
- all Bluetooth;
- workout timing;
- FIT export;
- Strava upload.

## Architecture

```
Chrome: SprintShift (github.io or file, unchanged role)      SprintShift Overlay (Swift, menu-bar app)
  window.SprintShiftOverlay.state()  ── read ~4×/s ──▶    draws the bar
  window.SprintShiftOverlay.run(cmd) ◀── buttons, ⌃⌥ ──    global shortcuts, snapping, faint/solid
                 (AppleScript: Chrome "execute javascript" in the SprintShift tab)
```

- **Link:** AppleScript `execute javascript`, run against the tab whose URL contains `sprintshift`.
  - No WebSocket, no localhost server and no change to how SprintShift is opened.
- **One-time setup:**
  1. In Chrome: View → Developer → **Allow JavaScript from Apple Events**.
  2. macOS asks once whether the helper may control Chrome.
- **When the bar shows:** there is a SprintShift tab, a ride is running (or paused, or its end question is open), and Chrome is not the frontmost app.
  - The helper watches the frontmost app and hides the bar when Chrome comes to the front.
- **The helper (Swift, about 400–600 lines):**

  | Part | How |
  |---|---|
  | Window | A non-activating `NSPanel` at floating level, with `canJoinAllSpaces` and `fullScreenAuxiliary` so it shows in other apps' full-screen Spaces |
  | Faint background | `NSVisualEffectView` blur |
  | Hover buttons | A tracking area on the panel. The panel takes mouse events, so no separate hover detection is needed |
  | Shortcuts | Carbon `RegisterEventHotKey` (needs no Accessibility permission) |
  | Saved positions | `UserDefaults`, one per display |
  | ⌃⌥V | Activates Chrome |
