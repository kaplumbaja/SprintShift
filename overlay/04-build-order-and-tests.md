# 4. Build order and tests

[← 3. Changes inside SprintShift](03-changes-inside-sprintshift.md) · Next: [5. The helper app →](05-helper-app.md)

0. **Before starting:** the Zwift Click keep-alive fix is in `main` (a separate SprintShift fix, see [chapter 3](03-changes-inside-sprintshift.md#not-part-of-the-overlay-the-zwift-click-keep-alive)).
1. **SprintShift:** the overlay hook and its tests.
2. **Helper** ([chapter 5](05-helper-app.md)): the panel showing `state()` live, with no styling yet. This proves the link and the full-screen behaviour.
3. **Helper:** the full design ([chapter 1](01-design.md)) (lines, colours, faint/solid, hover buttons, snapping, shortcuts).
4. **A real ride** with a full-screen video, checking:
   - the Click stays connected after 5 minutes or more;
   - the bar and buttons work without taking focus;
   - ending from the bar pauses and saves the ride, brings Chrome to the front with SprintShift's own End dialog open, and Cancel loses nothing.

## Done means

- All four steps pass.
- SprintShift's existing tests pass unchanged.
- A ride without the helper running behaves exactly as before.
- Only then, and only on your decision, the branch is merged into `main` (see [Overview](README.md#where-the-work-lives-branches)).
