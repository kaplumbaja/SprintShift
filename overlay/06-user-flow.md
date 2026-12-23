# 6. User flow, end to end

[← 5. The helper app](05-helper-app.md) · Next: [7. Implementation plan →](07-implementation-plan.md)

What the rider does, and what happens by itself: once at setup, and then on every ride.

## The short version

- **Once:** install the helper, allow two things, turn on "Start at login". About 5 minutes.
- **Every ride:** nothing extra. Use SprintShift in Chrome exactly as today. The bar appears by itself when you switch to another app, and goes away when you come back.
- **No pairing and no "connect" button.** The helper finds the SprintShift tab in Chrome by itself.

## How "connected" works

There is no pairing, port, code or account. The helper asks Chrome, through macOS's built-in AppleScript, whether a
tab with SprintShift is open, and reads the ride from that tab's overlay hook.

- **Allowed once, then for good:** Chrome's setting "Allow JavaScript from Apple Events" plus one macOS permission.
- **Found automatically:** every 5 s, and whenever you come to Chrome or leave it, the helper looks for a Chrome tab whose address contains "sprintshift" (upper or lower case) and that has the overlay hook. That covers both:
  - the github.io page;
  - a local `sprintshift.html`.
- **Requirement:** the SprintShift version you open must include the overlay hook. Until the hook is merged into `main` (and so on github.io), only a local copy from the `overlay` branch works.

## One-time setup

| Step | Who | What happens |
|---|---|---|
| 1. Signing certificate | Once, before the first build | Keychain Access creates a free self-signed "code signing" certificate, so macOS's permissions survive rebuilds ([chapter 5](05-helper-app.md#building-and-installing)) |
| 2. Install | Run `overlay/helper/scripts/install.sh` | Builds `SprintShift Overlay.app`, puts it in `~/Applications` and starts it. A bike icon appears in the menu bar |
| 3. Chrome setting | Rider, once, in the Chrome profile used for SprintShift | View → Developer → **Allow JavaScript from Apple Events** |
| 4. macOS permission | Rider, once | On first start the helper checks Chrome straight away, so macOS asks "SprintShift Overlay wants to control Google Chrome" during setup rather than mid-ride → **OK** |
| 5. Start at login | Rider, once | Menu-bar icon → **Start at login**. From now on the helper is always there, using almost no power while no ride runs |
| 6. Check | Rider, once | Menu-bar icon → shows "Connected to SprintShift" with a SprintShift tab open, or says exactly what's missing |

If step 3 or 4 is missed, nothing breaks. The menu and the bar say which step is missing.

## Every ride

| Moment | Rider | Happens by itself |
|---|---|---|
| Before | Opens SprintShift in Chrome as usual, connects trainer, Click and HR, picks the workout | The helper (already running since login) finds the tab within 5 s. No bar yet: no ride is running. Once the ride view is open, the bar shows READY while Chrome is not in front |
| Start | Presses Start in SprintShift | The helper sees a ride. The ⌃⌥ shortcuts become active |
| Switch away | Opens a video, a browser or work, in full screen or not | Chrome is no longer in front → the bar appears where it was last placed on this screen |
| Riding | Rides. Shifts with the Click. Optionally points at the bar for R / Pause / End, or uses ⌃⌥ shortcuts | The bar updates about 4×/s. It goes solid at 1:30 left, the countdown turns yellow for the last 10 s, and a new interval flashes green |
| Glance at SprintShift | Clicks Chrome, or presses ⌃⌥V | The bar hides while SprintShift is in view, and comes back when you leave it, also for another Chrome tab |
| End, from the bar | End → "End the ride? Yes" | The ride is paused and saved. Chrome comes to the front with SprintShift's own End dialog: end questions, Discard, .FIT, Strava ([chapter 3](03-changes-inside-sprintshift.md#ending-from-the-bar)) |
| End, in SprintShift | Presses End in SprintShift, as today | The same as always. The bar isn't involved |
| Plan done | (the workout ends by itself) | The bar shows **Plan done** with Keep riding / End. End brings up SprintShift's "Ride complete" question |
| After | Nothing | No ride → the bar stays hidden and the shortcuts are released. The helper waits quietly for the next ride |

**Starting a ride stays in SprintShift.** The bar has no Start button. A ride is set up and started where the devices
and workout are.

## What must stay true during a ride

- **The SprintShift tab stays open.** It can be a background tab or in another Chrome window.
- **Chrome keeps running.** Minimised is fine.

If either goes away:

| Event | What happens |
|---|---|
| The tab is closed or Chrome quits | The bar hides. Reopening SprintShift restores the ride (SprintShift's existing crash-safe autosave), and the bar finds it again within 5 s |
| The tab is reloaded | The same: the ride is restored and the bar reconnects by itself |
| The helper quits or crashes | SprintShift keeps riding and recording, completely unaffected. Starting the helper again picks the ride up |
| The Mac's display sleeps | Unchanged from today. A full-screen video normally keeps it awake |

## Nothing manual in between

Once set up, the rider never has to:
- open the helper;
- connect or pair anything;
- choose a tab.

The only manual moments are the ones the rider wants: placing the bar once per screen, and using the buttons or
shortcuts.
