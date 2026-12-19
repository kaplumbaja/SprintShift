# 7. Implementation plan: from concept to download

[← 6. User flow](06-user-flow.md) · [Overview](README.md)

From the agreed concept (chapters 1–6) to: the overlay hook live on github.io, the helper's code on GitHub, and a
**SprintShift Overlay** app you can download from the repository's Releases page.

**Who does what:**
- **Claude** writes the code, the tests and the release setup.
- **You** do the steps marked **🙋**:
  - the decisions;
  - the test rides;
  - the yes to each merge and push.

**Safety rule throughout:**
- `main` (and so github.io) changes only at the two marked merges, and only after you say yes.
- Each phase ends with a check. If the check fails, we fix it before going on.

## Phase 0: Zwift Click fix to `main` (prerequisite)

Branch `fix/click-keepalive-background`. The code and tests are already done.

1. **🙋 Test ride** on the fix branch, from a local copy:
   - Click connected;
   - another app in full screen for 10 minutes or more;
   - shift now and then.
2. **🙋 Yes** → merge into `main`, push. github.io gets the fix.

**Done when** the Click stays connected while SprintShift is in the background.

## Phase 1: the overlay hook in SprintShift (branch `overlay`)

1. Add `window.SprintShiftOverlay` (`version`, `state()`, `run()`) to `sprintshift.html` ([chapter 3](03-changes-inside-sprintshift.md)). It only adds code: no existing line changes behaviour.
2. `run('end')`: pause, save, then open SprintShift's own End dialog.
3. Tests in `tools/run-tests.mjs`:
   - every `state()` field, in every phase;
   - every command;
   - the End path loses nothing;
   - Cancel changes nothing.
4. Check in a browser with `sprintshift.html?demo`: call the hook from the console during a demo ride.

**Done when** the new tests pass, all existing tests pass unchanged, and a demo ride behaves exactly as before.

## Phase 2: helper skeleton and the key risk (branch `overlay`)

The goal is to prove the hardest parts before building the rest.

1. **🙋 Once, about 2 minutes:** create the self-signed "SprintShift Overlay Dev" certificate in Keychain Access. Claude gives the exact clicks.
2. Create `overlay/helper/`:
   - the Swift package;
   - `build-app.sh` and `install.sh`;
   - `Info.plist`.
3. ChromeBridge: find the tab, read `state()`, send commands, and show the error messages from [chapter 5](05-helper-app.md#chromebridge-the-only-link-to-sprintshift).
4. A plain, unstyled panel showing the raw numbers live.
5. **🙋 Check on your Mac:**
   - the Chrome setting and macOS permission prompts appear as described;
   - the panel shows over a **full-screen** video;
   - clicking it doesn't take the keyboard away from the video app.

**Done when** all three hold. This is the go/no-go point: if the full-screen part fails, we stop and rethink before
building more.

## Phase 3: the display rules (branch `overlay`)

1. The `OverlayRules` library: `RideState`, `DisplayRules`, `BarModel`, `Snapping`.
2. A test for every rule in [chapter 1](01-design.md) and every snap zone. `swift test` should run them; otherwise a small test program does.

**Done when** all the rules tests pass, without a screen or Chrome.

## Phase 4: the real bar (branch `overlay`)

1. BarView:
   - both lines and the colours from the readability table;
   - faint/solid and the blur;
   - the yellow countdown, the green flash, the R tick.
2. HoverController:
   - buttons on hover, with the 1 s linger;
   - the always-shown exceptions;
   - the helper's own "End the ride? Yes / No".
3. Placement: drag, snap zones, per-display memory, growing away from the edge.
4. HotKeys (the six ⌃⌥), the front-app watcher, and the menu-bar menu (including Start at login).
5. The `--demo` fake ride for checking the look without Chrome.
6. Screenshots of every state, compared side by side with the mockups in `mockups/`.

**Done when** every state in the mockups appears correctly in the demo, at your screen size.

## Phase 5: everything together, without hardware

With `sprintshift.html?demo` in Chrome and the helper running, go through the [chapter 6](06-user-flow.md) flow:
- start the ride, switch to a full-screen app, and check the bar appears;
- every button and shortcut;
- End from the bar: Chrome comes to the front with the End dialog, and Cancel loses nothing;
- Plan done;
- a tab reload, a helper restart, and the error messages (Chrome setting off, permission off).

**Done when** the whole checklist passes. Claude reports it with screenshots.

## Phase 6: 🙋 the real ride

One ride on the `overlay` branch (local copy) with your trainer, Click and HR and a full-screen video, checking:
- the Click stays connected for 10 minutes or more;
- the bar is readable at a glance from the saddle;
- the buttons and shortcuts work without leaving the video;
- ending from the bar leads into SprintShift's own End dialog, and the ride reaches .FIT and Strava as usual.

**Done when** you're happy with it. Anything you'd change goes back to the right phase first.

## Phase 7: release (🙋 yes needed for each step)

1. **Merge `overlay` into `main` and push.**
   - github.io gets the overlay hook. For everyone without the helper, nothing changes (Phase 1's check).
   - The helper's source and these docs go into the repository.
2. **Release automation:** a GitHub Actions workflow (`.github/workflows/overlay-release.yml`). On a tag such as `overlay-v1.0.0`, GitHub's own Mac machine:
   - builds the helper;
   - runs the rules tests;
   - zips `SprintShift Overlay.app`;
   - publishes it on the repository's **Releases** page.

   No local tools are needed; pushing the tag is enough.
3. **Tag `overlay-v1.0.0` and push it.** The download appears under Releases.
4. **Main README:** a short "Mac overlay" section linking the download and the 5-minute setup from chapter 6.

**Done when** the release page has the zip, and installing from that download on your Mac works through the chapter 6
setup.

## 🙋 Decision before Phase 7: how the download is signed

macOS treats downloaded apps by their signature:

| Option | Cost | What a downloader sees |
|---|---|---|
| **A. Ad-hoc signed** (free) | None | First open: macOS blocks it once → System Settings → Privacy & Security → **Open Anyway**. Then normal. The Chrome permission is asked again after each new version |
| **B. Developer ID + notarised** | Apple Developer Program, $99/year | Opens normally, like any app from the web. Permissions survive updates |

- **A** is fine if the download is mainly for you and a few riders you can tell about "Open Anyway".
- **B** is worth it once others download it without help.
- A can switch to B later without changing anything else.

## Phase 8: after the release

- **Updating SprintShift:**
  - the hook keeps its fields and commands, so the bar keeps working;
  - the hook's tests catch any accidental change;
  - if a field must change meaning, `version` goes up and the helper shows "Update SprintShift Overlay" until a new helper is released.
- **Updating the helper:** change, test, then tag `overlay-v1.x.y`. The workflow publishes the new download.
- **Release checklist** (kept in `overlay/helper/RELEASING.md`):
  1. rules tests;
  2. demo checklist from Phase 5;
  3. tag;
  4. check the Releases page.

## Order and size at a glance

| Phase | Where | 🙋 you | Rough size |
|---|---|---|---|
| 0 Click fix | `main` | test ride, yes to merge | done, waiting for the ride |
| 1 Hook | `overlay` | — | small: one session |
| 2 Skeleton + key risk | `overlay` | certificate, check on Mac | one session |
| 3 Rules | `overlay` | — | one session |
| 4 Real bar | `overlay` | look at screenshots | one or two sessions |
| 5 Together | `overlay` | — | one session |
| 6 Real ride | `overlay` | the ride | one ride |
| 7 Release | `main` + Releases | signing choice, yes to merge, push and tag | one session |
