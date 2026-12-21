# 3. Changes inside SprintShift

[← 2. How it works](02-how-it-works.md) · Next: [4. Build order and tests →](04-build-order-and-tests.md)

The overlay changes the main app in exactly one place: the overlay hook, `window.SprintShiftOverlay`.
Everything else for the overlay lives in this folder.

The hook is safe for the main app:
- It only **adds** code. No existing function, element or behaviour changes.
- It does nothing unless the helper calls it. Without the helper, SprintShift behaves exactly as before.
- SprintShift's existing tests must still pass unchanged.

## The overlay hook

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
| `rideView`: the ride view is open (with `ready`, the bar shows before Start) | `isRideView()` |
| `interval`: `index`, `count`, `timeLeftSec`, `elapsedSec`, `isFree` | `currentBlockIndex`, `parsedBlocks`, `blockTimeLeft`, `blockElapsed` |
| `target`: `kind` (`rpe` / `erg`), `rpe`, `rpeDescription`, `watts` | `currentTargetRpe`, `rpeDescription`, `rampWattsAt`, `ergWattsNow` |
| `gear`, `power`, `cadence`, `hr` | `gear`, `getAvg3s()`, `liveCadence`, `liveHr` |
| `ride`: `clockSec`, `totalSec` | `getRideClockSec()`, `getRideTotalSec()` |
| `next`: `null` on the last interval, else `durationSec`, `kind`, `rpe`, `watts`, `description`, `isSprint`, `isHard` (above zone 2, sprints included) | `parsedBlocks[currentBlockIndex + 1]` (as the ride view's Next bar) |
| `rpeRiseAvailable`, `rpeRiseLoggedAt` (record index of the latest press, for the 3 s green tick) | `rpeRiseAvailable()`, `rpeRises` |
| `devices`: `trainer`, `click`, `hr` (connected or not) | the existing connection state |

As built:
- `state()` also carries `version`, so one reading is enough to check it.
- `interval` and `target` are `null` until a workout is loaded; `next` is `null` on the last interval.
- `target.rpe` is `null` in ERG, and `rpeDescription` is then empty. A range comes as the app words it, one end per line (`3: Moderate …\n4: Somewhat hard …`); the helper joins them with "→".
- `devices` is `true` only when connected (reconnecting counts as not connected). The `?demo` trainer counts as trainer and HR.
- `run()` returns `false` when the command can't run now: `pauseToggle` while the End or "Ride complete" question waits, `end` before anything is recorded or after the ride is finished, `keepRiding` outside Plan done, `rpeRise` when not offered or paused, and any unknown command.
- A second `end` while the End question is open leaves it as it is, so answers already given stay.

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

### Ending from the bar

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

## Not part of the overlay: the Zwift Click keep-alive

SprintShift's Zwift Click keep-alive (every 25 s) runs on a normal timer. Chrome slows such timers in background tabs:
after 5 minutes, to about once a minute. This can drop the Click whenever SprintShift sits behind another app, overlay
or not.

So it is fixed in SprintShift itself, as its own change on its own branch (`fix/click-keepalive-background`), not as
part of the overlay. The overlay relies on it being in `main` before the overlay's real-ride test.
