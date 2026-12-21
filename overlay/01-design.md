# 1. Design

[← Overview](README.md) · Next: [2. How it works →](02-how-it-works.md)

Target screen: 15-inch MacBook Air, 1710 × 1107 points. Mockups: [`mockups/`](mockups/).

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

**Details:**
- **Free ride** (after Keep riding): "Free ride 05:12", counting up; no NEXT or LAST line.
- **"Trainer lost" / "HR lost"** (yellow, after the state word) only for a device that was connected earlier in this ride, so riding without an HR strap never keeps the bar solid.
- **State words:** RIDING (green), STOPPED (yellow, not pedalling), PAUSED (yellow), ENDING (yellow, SprintShift's End dialog is open), PLAN DONE (green).
- **R ✓** shows for its 3 s even without the mouse on the bar, so a ⌃⌥R press shows it worked.
- **End when the plan is done** goes straight to SprintShift's "Ride complete" question, without the bar's own Yes / No: nothing can be lost there.
- **Bottom snap position:** 140 pt above the screen's bottom edge, clear of the Dock and subtitles (to be tuned on screen).

## Faint and solid

| When | Look |
|---|---|
| More than 1:30 left | Faint: one line |
| Last 1:30 | Solid: two lines |
| Last 10 s | Solid, the countdown turns yellow |
| Last 15 s before a sprint or any interval above zone 2 | Solid, pink border |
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
- **In a tab, not in the bar ([mockup 06](mockups/06-button-tab.png)):** the buttons appear in a small tab attached under the bar's right end. The bar never gets wider.
  - The tab faces into the screen: below the bar when the bar is in the top half of the screen, above it in the bottom half.
  - It is square where it joins the bar and rounded on its free side, so it reads as part of the bar.
  - The "End the ride? Yes / No" question and the always-shown buttons (paused, Plan done) use the same tab.
  - Order in the tab: **R** │ **Pause** **End**.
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
- about 1060–1090 pt (64 %) wide, with or without buttons;
- the button tab adds about 36 pt in height under (or over) the bar's right end, about 225 pt wide, only while it shows.

These widths assume the longest RPE description.
