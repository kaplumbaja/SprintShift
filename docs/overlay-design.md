# Ride bar overlay (macOS): design

Status: design agreed 2026-12-19. Implementation is step 2 and not decided yet.

A small always-on-top bar that shows SprintShift's ride line while another app runs in full screen on the Mac
(a video, a browser, work). Target screen: 15-inch MacBook Air, 1710 × 1107 points.

Mockups: [`overlay-design/`](overlay-design/). Images 01–04 show the final design.
Image 05 is an earlier concept: its placement and shortcut parts still apply, but its colours and button rules do not.

## Content

**Top line, always shown** (same content as today's setup ride line, plus the RPE description):

state · Interval `mm:ss` `n/N` · Target RPE `x` `~W` · RPE description · Gear · W · rpm · bpm · ride time `/ total`

- The RPE description is the app's own wording (`rpeDescription`, `RPE_FEEL`), e.g. "Super hard · 1–3 words, fast breathing".
- RPE range (e.g. 3–4): both ends, "Moderate → Somewhat hard".
- ERG interval: "ERG 290 W", no RPE description.

**Second line: everything about the next interval**

`NEXT` · duration · RPE · `~W` · the coach's description, e.g. "NEXT 3:00 RPE 3 ~180 W easy spin, nasal breathing".

- Shown during the last 1:30 of each interval. Intervals of 1:30 or shorter show it the whole time.
- Before a sprint, the label is a pink "SPRINT IN 4s" (as the ride view's Next bar does today).
- On the last interval: "LAST · finish strong".
- Before the last 1:30, nothing about the next interval is shown.

## Faint and solid

| When | Look |
|---|---|
| More than 1:30 left | Faint: one line |
| Last 1:30 | Solid: two lines |
| Last 10 s | Solid, the countdown turns yellow |
| First 5 s of a new interval | Solid, green border and green target |
| R pressed (button or shortcut) | Solid for 3 s |
| Paused, Stopped, trainer or HR lost, End question, Finished | Solid until dealt with |

Faint only makes the **background** see-through (about 88 % opaque, with a blur behind it). The text is never faded.

## Readability

Every text colour reaches at least 8.3 : 1 contrast, even with the faint bar over a white screen:

| Text | Colour | Worst case |
|---|---|---|
| Numbers | `#ffffff`, weight 800 | 12.6 : 1 |
| Labels, units, descriptions, NEXT | `#cbd5e1` | 8.5 : 1 |
| RIDING, new target (green) | `#6ee7b7` | 8.3 : 1 |
| Countdown, last 10 s (yellow) | `#fcd34d` | 8.8 : 1 |
| SPRINT IN (pink) | `#fecdd3` | 8.9 : 1 |

No darker greys (today's `#64748b` reaches only 3.8 : 1). Numbers and labels are told apart by weight, not by dimming.

## Buttons

Order at the right end of the top line: ride time │ **R** │ **Pause** **End**

- **Shown only while the mouse is over the bar**, and for 1 s after it leaves. The bar turns solid while they show.
- The bar grows only on the side away from the screen edge (normally to the right), so the numbers never move under the mouse.
- **Exceptions, always shown:**
  - While paused: Resume and End.
  - After End is pressed: "End the ride? Yes / No", in place of the buttons, until answered.
- **R** logs an RPE rise (`logRpeRise`). After a press it shows "R ✓" in green for 3 s.
  - Shown only when `rpeRiseAvailable()` is true: LIT rides, or the workout type is unknown. On HIIT and SIT rides, R and its divider are left out.
- **Pause** becomes **Resume** while paused.
- The bar never takes keyboard focus or full screen away from the app below.

## Placement

- Drag it anywhere.
- It snaps to:
  - the top edge, hanging from the screen with square top corners (it sits on the notch row on a MacBook);
  - the bottom edge, above subtitles;
  - the top left and top right corners.
- The position is remembered for each screen. With a second display, the user chooses which screen it uses.
- It appears when the user leaves SprintShift during a ride and hides when they return.

## Shortcuts (global, from any app)

The plain keys (arrows, Space, E, R, V) belong to the app in front, so the overlay uses ⌃⌥:

| Action | Shortcut |
|---|---|
| Pause / resume | ⌃⌥ Space |
| Show / hide the bar | ⌃⌥ B |
| Gear up / down | ⌃⌥ ↑ / ↓ |
| Sprint / recovery gear | ⌃⌥ S |
| Log RPE rise | ⌃⌥ R |
| Back to SprintShift | ⌃⌥ V |

The Zwift Click works as always.

## Size

One size: the one in the mockups, which uses the app's own font and spacing (Inter 14 px, as the setup ride line).

Measured on 1710 pt:
- about 1090 pt (64 %) with no buttons;
- about 1310 pt (77 %) with R, Pause and End;
- about 1255 pt (73 %) with Pause and End only, on HIIT and SIT rides.

These widths assume the longest RPE description.

## Step 2: implementation concept (agreed 2026-12-19, not built yet)

### Why a native helper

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

### Architecture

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

### Required: the overlay hook in SprintShift

The helper reads SprintShift only through a small, stable interface, never through the page's element IDs or texts.
This is part of the build, not an option. A SprintShift change can then never silently break the bar, as long as the
hook keeps its shape.

In `sprintshift.html`, inside the app's closure, add about 40–60 lines:

```js
window.SprintShiftOverlay = {
  version: 1,
  state() { /* returns the object below, built from `state` and the existing helpers */ },
  run(cmd) { /* one of the commands below; returns true if it ran */ }
};
```

**`state()`** returns plain JSON, computed from data SprintShift already has:

| Field | From |
|---|---|
| `phase`: `ready` · `riding` · `paused` · `stopped` · `endQuestion` · `planDone` · `finished` | `workoutRunning`, `stoppedNow`, `endPrompt`, `workoutFinished`, open dialog |
| `interval`: `index`, `count`, `timeLeftSec`, `elapsedSec`, `isFree` | `currentBlockIndex`, `parsedBlocks`, `blockTimeLeft`, `blockElapsed` |
| `target`: `kind` (`rpe` / `erg`), `rpe`, `rpeDescription`, `watts` | `currentTargetRpe`, `rpeDescription`, `rampWattsAt`, `ergWattsNow` |
| `gear`, `power`, `cadence`, `hr` | `gear`, `getAvg3s()`, `liveCadence`, `liveHr` |
| `ride`: `clockSec`, `totalSec` | `getRideClockSec()`, `getRideTotalSec()` |
| `next`: `null` on the last interval, else `durationSec`, `kind`, `rpe`, `watts`, `description`, `isSprint` | `parsedBlocks[currentBlockIndex + 1]` (as the ride view's Next bar) |
| `rpeRiseAvailable`, `rpeRiseLoggedAt` (record index of the latest press, for the 3 s green tick) | `rpeRiseAvailable()`, `rpeRises` |
| `devices`: `trainer`, `click`, `hr` (connected or not) | the existing connection state |

The helper applies all the display rules itself (1:30, the last 10 s, the first 5 s, faint/solid) from these numbers.

**`run(cmd)`** calls the app's own functions, so all of SprintShift's logic, logging and saving still happens:

| Command | Calls |
|---|---|
| `pauseToggle` | `toggleWorkoutTimer()` |
| `end` | See "Ending from the bar" below |
| `keepRiding` | `keepRiding()`, when the plan is done (the app's "Ride complete" question) |
| `rpeRise` | `logRpeRise()` |
| `gearUp` / `gearDown` | `shiftGear(1)` / `shiftGear(-1)` |
| `sprintToggle` | `toggleSprintMode()` |

### Ending from the bar (owner decision 2026-12-19)

The rule: nothing is lost, and the ride always ends through SprintShift's own End dialog. That dialog holds the end
questions, Discard, and the .FIT and Strava steps.

"End the ride? Yes" on the bar does this:

1. **`run('end')` in SprintShift:**
   1. If the ride is running, pause it (`toggleWorkoutTimer()`). Pausing keeps every record; the ticker goes on recording the break, as an in-app pause does.
   2. Save the session (`saveSession()`), so the ride survives even a crash or reload from here on.
   3. Open the app's own End dialog (`endWorkoutEarly()`), exactly as pressing End in the app does.
2. **The helper** then brings Chrome to the front, on the SprintShift tab (AppleScript: set that tab active, activate Chrome). The full-screen app stays in its own Space. The bar hides, because Chrome is now in front.
3. **The rider finishes in SprintShift's own dialog:**
   - **End ride:** finishes as usual (`finishWorkout`, .FIT, Strava upload).
   - **Discard:** throws the ride away, with its own Yes / No.
   - **Cancel:** leaves the ride paused with nothing lost, and Resume continues it.

The plan's own end works the same way. When the plan is done, SprintShift opens its "Ride complete" question
(`askRideEnd`), and the bar shows **Plan done**. Keep riding (`keepRiding()`) works from the bar. **End** brings Chrome
to the front with that question already open.

Tests:
- `run('end')` while riding leaves the ride paused and saved, with every record kept and the End dialog open.
- Cancelling that dialog changes nothing.

**Tests** (tools/, with the existing suite):
- `state()` returns every field above, for ready, riding, paused, the last interval, ERG and sprint-next.
- Each `run()` command has the same effect as the matching button.

**Versioning:**
- `version` goes up only when a field or command changes meaning.
- The helper checks it. If the hook is missing or newer than the helper knows, the bar shows "Update SprintShift Overlay" or "Reload SprintShift" instead of wrong numbers.

### Also in the build: background tabs

Chrome slows timers in hidden tabs: after 5 minutes, about one wake-up a minute.
- **Ride clock:** already safe. It runs from a Web Worker (`tickWorker`), and Bluetooth data arrives as events.
- **Zwift Click keep-alive** (`clickKeepAliveTimer`, every 25 s): runs on a normal timer, so it can be slowed to once a minute. Drive it from the worker tick too, so the Click stays connected while SprintShift is behind another app.
- Recommend adding SprintShift to Chrome's "Always keep these sites active" (Memory Saver), so the tab is never discarded.

### Build order

1. **SprintShift:**
   - the overlay hook and its tests;
   - the Click keep-alive on the worker.
2. **Helper:** the panel showing `state()` live, with no styling yet. This proves the link and the full-screen behaviour.
3. **Helper:** the full design above (lines, colours, faint/solid, hover buttons, snapping, shortcuts).
4. **A real ride** with a full-screen video, checking:
   - the Click stays connected after 5 minutes or more;
   - the bar and buttons work without taking focus;
   - ending from the bar pauses and saves the ride, brings Chrome to the front with SprintShift's own End dialog open, and Cancel loses nothing.
