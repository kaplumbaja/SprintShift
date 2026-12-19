# SprintShift Overlay

A new, separate feature. It shows SprintShift's ride bar on top of another app running in full screen on the Mac
(a video, a browser, work), so you can ride without looking at SprintShift itself.

**Status:** design and implementation concept agreed on 2026-12-19. Nothing is built yet.

## Golden rule: the overlay never affects SprintShift's main functionality

- Everything for the overlay lives in this `overlay/` folder: the design, the mockups and, later, the helper app's source code.
- Riding, Bluetooth, workouts, .FIT and Strava work exactly as before, whether or not the overlay is installed or running.
- SprintShift changes in exactly one place: a small add-on, the overlay hook, that does nothing unless the overlay calls it ([chapter 3](03-changes-inside-sprintshift.md)).
- If the overlay helper is never installed, SprintShift behaves exactly as it does today.

## Chapters

| # | Chapter | What it covers |
|---|---|---|
| 1 | [Design](01-design.md) | What the bar shows and how it looks and behaves: both lines, faint and solid, colours, buttons, placement, shortcuts, size |
| 2 | [How it works](02-how-it-works.md) | Why Chrome alone can't do it, the small Mac helper app, and how it talks to SprintShift |
| 3 | [Changes inside SprintShift](03-changes-inside-sprintshift.md) | The one change to the main app (the overlay hook), including ending a ride from the bar |
| 4 | [Build order and tests](04-build-order-and-tests.md) | The steps to build it, and how each step is checked |
| 5 | [The helper app](05-helper-app.md) | How the Mac helper is built: its parts, window, shortcuts, placement, installing, signing and testing |
| 6 | [User flow, end to end](06-user-flow.md) | What you do once at setup and on every ride, how the helper finds SprintShift, and what happens by itself |
| 7 | [Implementation plan](07-implementation-plan.md) | The phases from concept to a release on GitHub: who does what, the checks, and the signing decision |

Mockups are in [`mockups/`](mockups/):
- Images 01–04 show the final design, except that the buttons now sit in a tab below or above the bar (image 06, look A).
- Image 05 is an early concept. Only its placement and shortcut parts still apply.

## Where the work lives (branches)

The overlay is developed on its own Git branch, `overlay`, not on `main`.
- `main` is the version of SprintShift you use and that github.io serves. Nothing on the branch reaches it, or you, until it is merged.
- "Merging into main" means taking the branch's finished work into `main`. It is done only when you decide to, after a real test ride.
- Until then, `main` stays exactly as it is.
