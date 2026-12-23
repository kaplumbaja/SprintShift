# 5. The helper app

[← 4. Build order and tests](04-build-order-and-tests.md) · Next: [6. User flow →](06-user-flow.md)

How the **SprintShift Overlay** Mac app is built: its parts, how they work together, and how it is built, installed
and tested. Concept agreed on 2026-12-19. Not built yet.

## At a glance

- **What it is:** a small menu-bar app with no Dock icon and no main window. Its only window is the bar.
- **Language and tools:** Swift 6, built with Apple's command-line tools (already installed; Swift 6.3, macOS 26.7). No Xcode needed.
- **Size:** about 800–1,000 lines of Swift, plus tests.
- **Libraries:** none beyond Apple's own (AppKit, SwiftUI, Carbon hot keys, ServiceManagement).
- **Talks to:** SprintShift in Chrome, through the overlay hook ([chapter 3](03-changes-inside-sprintshift.md)) and nothing else.

## Folder layout

Everything stays inside `overlay/`, so it never touches SprintShift's own files.

```
overlay/helper/
  Package.swift                 Swift package: one app, one rules library, tests
  Sources/
    OverlayRules/               pure logic, no windows: fully unit-tested
      RideState.swift           the hook's state() JSON as Swift types (version 1)
      BarModel.swift            what the bar should show right now
      DisplayRules.swift        state + clock → BarModel (1:30, 10 s, 5 s, faint/solid…)
      Snapping.swift            snap zones and grow direction, from a frame and a screen
    SprintShiftOverlay/         the app
      App.swift                 start-up, menu-bar item, launch at login
      ChromeBridge.swift        AppleScript link: find the tab, read state(), run(cmd)
      Poller.swift              reads state() ~4×/s in a ride, seldom otherwise, off the main thread
      BarPanel.swift            the floating window
      BarView.swift             SwiftUI drawing of BarModel
      HoverController.swift     buttons on hover, 1 s linger, the exceptions
      HotKeys.swift             the six ⌃⌥ shortcuts
      Placement.swift           drag, snap, saved position per display
      FrontAppWatcher.swift     show the bar when Chrome is not in front
  Tests/OverlayRulesTests/      tests for every display rule and snap zone
  Resources/Info.plist          app identity and the permission text
  scripts/build-app.sh          builds SprintShift Overlay.app and signs it
  scripts/install.sh            copies it to ~/Applications and starts it
```

**Why `OverlayRules` is a separate library:** every "what should the bar look like now" decision lives there as plain
functions. That makes them testable without a screen, Chrome or a ride. The app part only draws what the rules say.

## How the parts work together

```
          every 250 ms in a ride
Poller ──────────────▶ ChromeBridge ──AppleScript──▶ Chrome tab: SprintShiftOverlay.state()
  │                                                        (JSON)
  ▼
DisplayRules(state, now) ──▶ BarModel ──▶ BarView in BarPanel
  ▲                                         │ buttons
FrontAppWatcher (show/hide)                 ▼
HotKeys ──────────────────────────────▶ ChromeBridge.run("pauseToggle" …)
```

### ChromeBridge: the only link to SprintShift

- Uses Chrome's AppleScript command `execute javascript`. The script runs off the main thread, so the bar never stutters while Chrome answers.
- **Finding the tab:** it looks through Chrome's windows and tabs for a URL containing `sprintshift` that answers `typeof SprintShiftOverlay`.
  - It remembers that window and tab, and searches again only if a call fails (for example, after the tab was closed or moved).
  - With several SprintShift tabs open, it uses the one with a ride running.
- **Reading:** `JSON.stringify(SprintShiftOverlay.state())` is decoded into `RideState`. It must answer within 300 ms; otherwise the reading is skipped.
- **Commands:** `SprintShiftOverlay.run("…")` is sent once. The next reading shows the effect.
  - For `end`, the bridge then makes the SprintShift tab active and brings Chrome to the front ([chapter 3](03-changes-inside-sprintshift.md#ending-from-the-bar)).
- **Problems it recognises, each with a clear message on the bar instead of wrong numbers:**

  | Situation | Bar shows |
  |---|---|
  | Chrome not running, or no SprintShift tab | Nothing: the bar stays hidden |
  | "Allow JavaScript from Apple Events" is off in Chrome | "Turn on Chrome → View → Developer → Allow JavaScript from Apple Events" |
  | Permission to control Chrome declined in macOS | "Allow SprintShift Overlay in System Settings → Privacy & Security → Automation" |
  | Hook missing (an old SprintShift tab) | "Reload SprintShift" |
  | Hook `version` newer than the helper knows | "Update SprintShift Overlay" |
  | No answer for 3 s | Last values greyed out, with "SprintShift not responding" |

### Poller and DisplayRules

- The poller reads `state()` as often as a ride needs it (`PollPace`):

  | Situation | Looks at Chrome |
  |---|---|
  | A ride exists | every 250 ms |
  | Trainer connected and pedals turning (3 s of pedalling starts a ride) | every 0.5 s |
  | Trainer connected | every 2 s |
  | No trainer, no SprintShift tab, or the ride is finished: pedalling starts nothing | every 5 s, in all SprintShift tabs |
  | Chrome not running | every 30 s, in case its launch was missed |

- It also looks at once when Chrome launches, comes to the front or is left, and when the Mac wakes up. A ride started by a click in Chrome therefore shows as soon as you leave Chrome.
- While a trainer is connected or a ride exists, macOS may not slow the helper down (App Nap). The Mac may still sleep.
- The bar's own 250 ms tick (countdown, hover) runs only while the bar is on screen.
- `DisplayRules` turns the state and the current time into a `BarModel`:
  - which lines show;
  - every text and its colour;
  - faint or solid;
  - which buttons;
  - the green R tick;
  - the "Plan done", paused and device-lost states.

  All the rules from [chapter 1](01-design.md) are here, and only here.
- **Smooth countdown:** between two readings, the bar counts the interval timer down itself from the last `timeLeftSec`. It never shows a value jumping back and forth, even if a reading is late.

### BarPanel: the window

| Need | How |
|---|---|
| Visible over other apps' full-screen Spaces | `NSPanel` with `collectionBehavior` `.canJoinAllSpaces` and `.fullScreenAuxiliary`, at a level above normal windows |
| Never takes focus from the app in front | `.nonactivatingPanel` style. `becomesKeyOnlyIfNeeded` is on and `canBecomeKey` is off, so the full-screen app keeps the keyboard |
| A button works on the first click | The view accepts the first mouse click (`acceptsFirstMouse`) |
| See-through, text at full brightness | `NSVisualEffectView` (blur) behind the text, about 88 % dark when faint and opaque when solid. The text sits on top, never faded |
| No title bar or shadow seams | Borderless, with rounded corners drawn by the view |
| Exact size | Width and height follow the content. The side away from the nearest screen edge grows, the other side stays put. The buttons sit in a tab below or above the bar, so only the height changes on hover |

### HoverController

- A tracking area on the panel sees the mouse enter and leave. The panel takes mouse events itself, so no extra hover detection is needed.
- **On enter:** the buttons show and the bar turns solid. **On leave:** they hide again after 1 s.
- **Always shown, whatever the mouse does:**
  - Resume and End while paused;
  - "End the ride? Yes / No" until it is answered;
  - Keep riding and End when the plan is done.
- "End the ride? Yes / No" is the helper's own question. Only Yes sends `end`, and No just closes it.

### HotKeys

- Carbon `RegisterEventHotKey`: shortcuts that work from any app, with no Accessibility permission needed.
- The six ⌃⌥ shortcuts are listed in [chapter 1](01-design.md#shortcuts-global-from-any-app).
- They are registered only while a ride exists. They are freed again when the ride ends, so ⌃⌥ combinations are never taken away from other apps for nothing.
- If another app already owns a combination, the menu-bar menu shows which one is unavailable.

### Placement

- **Drag:** anywhere on the bar except the buttons.
- **Snap zones** (within 24 pt of the spot, while dragging):
  - top edge: hangs from the screen, square top corners, on the notch row;
  - bottom edge: above the Dock and subtitles;
  - top left and top right corners.
- **Saved per display** (`UserDefaults`, keyed by the display's ID) as a snap zone or a free position. If that display is gone, the bar uses the main screen's saved position, or the top edge.
- **Growing:** the buttons and the second line always grow away from the nearest screen edge, so nothing moves under the mouse and nothing goes off screen. The saved place includes the bar's size, so the bar comes back to the same spot after it was hidden.

### FrontAppWatcher

- Listens for `NSWorkspace` notifications about which app is active.
- The bar shows when all of these hold:
  - a SprintShift tab has a ride (riding, paused, the end question, or the plan done);
  - SprintShift itself is not in front: Chrome is not the frontmost app, or its SprintShift page can't be seen (another tab, or another Space);
  - the user hasn't hidden it with ⌃⌥B.
- It hides when SprintShift comes to the front, so you're never looking at the bar and SprintShift at the same time.

### Menu-bar item

A small bike icon, with a menu:
- **Show bar now / Hide bar** (also ⌃⌥B);
- **Reset position**;
- **Open SprintShift** (⌃⌥V);
- **Start at login** (`SMAppService`);
- **Shortcuts:** which are active, and which are taken by another app;
- **Quit.**

When something is wrong (see ChromeBridge), the menu shows the same message as the bar.

## Building and installing

1. `scripts/build-app.sh`:
   - builds a release version with `swift build -c release`;
   - wraps it into `SprintShift Overlay.app` with `Info.plist`;
   - signs it.
2. **`Info.plist` keys:**
   - `LSUIElement = true`: menu-bar only, no Dock icon;
   - `NSAppleEventsUsageDescription`: the text macOS shows when asking for permission to control Chrome, "to read your ride and send Pause, End and RPE rise to SprintShift";
   - bundle ID `local.sprintshift.overlay`.
3. `scripts/install.sh` copies the app to `~/Applications` and starts it.
4. **First start:**
   - macOS asks once whether it may control Chrome → Allow;
   - in Chrome, View → Developer → Allow JavaScript from Apple Events (once).

**Signing (one detail):** macOS remembers the "may control Chrome" permission per app signature. This Mac has no signing
certificate yet, so a simple ad-hoc signature would make macOS ask again after every rebuild. Fix, once:
- create a free self-signed "code signing" certificate in Keychain Access, named "SprintShift Overlay Dev";
- `build-app.sh` signs with it, and the permission then survives rebuilds.

The app is for this Mac only, so there's no Apple Developer account, notarisation or App Store.

## Testing

| Level | What | How |
|---|---|---|
| Rules | Every rule of chapter 1: 1:30 and short intervals, last 10 s, first 5 s, faint/solid, sprint-next, last interval, ERG, RPE ranges, R only on LIT, R tick 3 s, paused/end/plan-done exceptions, device lost, grow direction, snap zones | `swift test` on `OverlayRules`. No screen or Chrome needed |
| Bridge | Reading and commands against SprintShift's demo mode (`sprintshift.html?demo`) | Run by hand: start a demo ride, check the bar follows it and that every button and shortcut acts |
| Demo source | Running the bar without Chrome at all | A built-in fake ride (`--demo` flag) that plays a short workout through `DisplayRules`. Used to check the look and placement on screen |
| Real ride | [Chapter 4](04-build-order-and-tests.md), step 4 | Full-screen video, Click connected for 10 min or more |

Check when starting: whether Swift's test framework (`swift test` with Swift Testing) runs with the command-line tools
alone. If it doesn't, the rules tests run as a small test program instead, with the same checks.

## As built

- **Tests:** `scripts/test.sh` runs the rules tests. With only the command-line tools installed, Swift Testing is there but off the default search paths; the script adds them. On GitHub's Mac machines (with Xcode) it runs plain `swift test`.
- **Font:** Inter is bundled (`Resources/Fonts`, SIL Open Font License) and loaded at start-up; without it the bar falls back to the system font.
- **When problems show on the bar:**
  - "Allow JavaScript from Apple Events" off, or the helper too old: whenever Chrome isn't in front, so setup can't be missed.
  - Hook missing (an old SprintShift tab), permission declined, other Chrome errors: on the bar only if a ride was running; otherwise in the menu only.
- **Display choice:** dragging the bar to a screen makes that screen the bar's screen. The menu's "Show the bar on" lists the screens when there is more than one.
- **Switches for checking:**
  - `--demo`: a made-up ride in the real bar, no Chrome; the buttons and shortcuts act on it.
  - `--raw`: the plain panel of raw numbers instead of the bar.
  - `--render <folder>`: a picture of every bar state.
  - `--check-shortcuts`: registers the ⌃⌥ shortcuts once, says which another app owns, and frees them.
- **Reaching the hook:** Chrome runs AppleScript's `execute javascript` in an isolated world. It shares the page's elements but not its variables, so `window.SprintShiftOverlay` is invisible there. Each call therefore adds a small script element: it runs in the page, calls the hook, leaves the answer in the attribute `data-sprintshift-overlay` on `<html>`, and the bridge reads and removes it. This needs a page without a policy against inline scripts (SprintShift and github.io have none).
- **Log:** status changes, tab scans and the bar showing or hiding go to the system log (`/usr/bin/log stream --predicate 'subsystem == "local.sprintshift.overlay"'`).
- **Release:** `.github/workflows/overlay-release.yml` builds, tests, zips and publishes on a tag `overlay-v…`. `VERSION` from the tag goes into the app.

## Not in the first version

- A settings window: the menu-bar menu is enough.
- Other browsers: Edge works the same way and could be added, but Chrome only for now.
- Choosing a different bar size, and changing the shortcuts.
