# Scrolling: behavior

What the Scrolling module does (`Sources/CanifKit/Scroll`). The values were measured on a 120 Hz display:
a tool sends wheel notches to a test window and records every event that comes out (time, distance,
phases).

## What gets handled
- A wheel notch (a non-continuous event). Continuous scrolling (trackpad, Magic Mouse) goes through as is.
- Notches from Logi Options+ too, although it marks them continuous (one event per notch, no phase). Its
  thumb wheel goes through as is.
- The target app uses its own settings if it's in the list. In "Only in these apps" mode, an app that isn't
  in the list receives the notches as is (no smoothing, no reversing).

## Direction
1. Sideways Key held: a vertical notch becomes horizontal, and the other way around. The swap happens on
   output: if you release the key mid-scroll, the rest goes out on the original axis (and if you press it
   mid-scroll, the rest changes axis). The choice of axis settings (smoothing, reversing) follows the
   swapped axis. A swapped notch that goes through without smoothing keeps its lines; Quartz recomputes its
   points (8 per line).
2. Reversing: per axis (the general switch and the axis switch).
3. Raw Key held: no smoothing. The notch goes through, reversed if needed.
4. Axis without smoothing (smoothing off, or off for that axis): the notch goes through for that axis,
   reversed if needed; the other axis is smoothed separately.

## Distance of a notch
`distance = max(step, |notch delta in points|) × speed`, times 5 if the Fast Key is held.
The line delta and the "fixed" delta don't count (checked by falsifying them one at a time). A notch from an
ordinary mouse is worth 10 points; a wheel spun quickly gives more.

## Smoothing (per axis)
On every display frame:
- each notch adds its distance to a target;
- a first position closes a share `f` of its gap to the target;
- a second position closes 23% of its gap to the first;
- the second position's progress is sent, truncated to the pixel, if it reaches the dead zone (a hidden
  setting, 1 by default). Otherwise nothing is sent, and that share is lost.

Notches add up: a burst has no acceleration of its own (checked from 1 to 40 notches, 25 to 200 ms apart).
A notch in the other direction brings the target back to the first position: what it hadn't covered yet is
lost, and the momentum already gained dies down. `f` depends on the Duration setting:

| Duration | 1 | 1.5 | 2 | 2.5 | 3 | 3.5 | 4 | 4.35 | 4.5 | 5 |
|---|---|---|---|---|---|---|---|---|---|---|
| f | 0.561 | 0.461 | 0.380 | 0.307 | 0.240 | 0.180 | 0.123 | 0.084 | 0.070 | 0.019 |

(The full table, in quarter-point steps, is in `ScrollAnimator.durationTable`; each value follows the
frame-by-frame measurement.)

## Events sent
- One frame every 8.3 ms at 120 Hz, steady to ±1 ms (sent from a separate thread). The first movement goes
  out two frames after the event that starts the contact.
- A copy of the original notch, with its direction applied, made continuous, with the distance in points.
- Contact: from the first notch until 0.18 s after the last one. Momentum: after that, until 0.315 s after
  the last movement. A notch during momentum opens a new contact without losing the distance left to cover.
- Without the simulated trackpad: an event with no movement marks the start of the contact and its end (two
  in a row when a notch interrupts momentum); phases are zero.
- Simulated trackpad (the "Behave like a trackpad (experimental)" setting): scroll phases (began, changed, ended), then momentum phases (began, changed, ended),
  and trackpad gestures (began, an update on every frame of the contact, ended). Same distance.
- Even out: the real time step is normalized to 60 Hz, and the truncated share is kept for the next frame; a
  frame with no pixel still sends an event. The result is close to the measurement, not identical
  (experimental).

## Keys
- Fast Key (×5) and Raw Key: they count at the moment of the notch (a notch already under way doesn't
  change). The Sideways Key counts on every frame (see Direction).
- A "scrolling" button binding plays the same role as the key.
- iPhone Mirroring always receives the simulated trackpad.

## Target
The target app is the one that owns the window under the pointer, even behind another app and whatever the
window's level (a window at screen saver level counts). The Dock, the menu bar, Control Center and canif's
island are never targeted.
Each frame goes out at the pointer's current position: at the old position, macOS would pull the pointer
back there, and it would stay frozen while scrolling.

## Known limits
- Duration 5 or dead zone 0: momentum stops 0.315 s after the last pixel, as with other durations; the next
  notch then covers a little less.
- Even out: approximate (see above), experimental.

## Saved settings
Same keys as before (`smooth`, `step`, `applications`...). Once settings have been saved, a missing switch
means "off".
