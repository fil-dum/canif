# Logitech mice (HID++) in canif

Written for canif from Logitech's HID++ 2.0 protocol (public documentation).

## What is read and changed on the mouse
- Links: the vendor interface of a Bluetooth mouse (page 0xFF43) or of a USB receiver (page 0xFF00), opened
  without exclusive access. Requires the Input Monitoring permission.
- A directly connected mouse answers to number 0xFF. A receiver answers in HID++ 1.0: canif turns on its
  connection notices (register 0x00), asks it to report the mice already there (register 0x02) and probes
  slots 1 to 6. Notice 0x41 says that a mouse arrives or leaves.
- On start: protocol version, name (0x0005), list of controls (0x1B04, function 1) and their diversion state
  (function 2).
- Temporary diversion (0x1B04, function 3) of only the controls needed: those of active bindings and of
  scrolling keys (global and per app, while the Scrolling module runs). While recording, every control that
  can be diverted. Never the two main buttons.
- One diversion update at a time; what is needed is read again after each answer. A failure is retried
  (3 times, 1 s apart); so is a mouse that doesn't answer on start (2 times).
- canif keeps a note of the controls it diverts (`logitech.diverted`). On start, a temporary diversion in
  that note comes from a canif that was stopped abruptly: it is given back or taken over. A diversion that
  isn't in the note, a permanent diversion or a new function is another app's setting: canif doesn't touch it
  until a binding asks for it.
- canif's software identifiers rotate from 0x09 to 0x0E: a late answer is never mistaken for the next one,
  and an answer with another identifier comes from another app.
- Receiver: register 0x00 is read, then the connection notices are added to it (other apps' settings stay).
- Presses arrive through event 0 of 0x1B04 (the list of pressed controls): canif derives presses and releases
  from it.
- When the mouse reconnects (0x1D4B event, notice 0x41, Mac waking up), canif sets its diversions again. When
  the module or canif stops (including by kill or Ctrl-C), all controls are given back, even those whose
  diversion got no answer, and a held button is released.
- The Logitech module runs with the Buttons module: without it, a scrolling key on a Logitech button does
  nothing.

## Binding codes (`buttonBindings`)
- Gestures 0x00C3 → 1000, wheel 0x00C4 → 1001, virtual gesture 0x00D7 → 1002, left 0x0050 → 1003,
  right 0x0051 → 1004, middle 0x0052 → 1005, back 0x0053 → 1006, forward 0x0056 → 1007.
- Others: 2000 + CID (the POP Mouse's Emoji button: 0x0108 → 2264).
- Standard equivalents: middle → button 2, back → 3, forward → 4.

## A press
1. The button engine first (binding, or recording in progress). A "Logitech" action runs on the mouse that
   received the press.
2. Otherwise, a scrolling key of the app under the pointer.
3. Otherwise, a control that has a standard equivalent becomes that click again, at the pointer's current
   position.
The release always goes where the press went.

## Logitech actions (from the protocol)
- SmartShift (0x2111, otherwise 0x2110): free-spin ↔ ratchet.
- Sensitivity (0x2201): next or previous value in the mouse's list, wrapping around; a range gives the usual
  steps it contains.
- Device 1 to 3 (0x1814): without waiting for an answer.
- Fine wheel and wheel direction (0x2121, bits 0x02 and 0x04). Thumb wheel (0x2150).
- Pointer speed (0x2205): 50, 75, 100, 125, 150%.
- A short message in the island gives the new state. If the mouse doesn't have the function, the message says
  so.

## Notices on the Buttons page
- Another app: a permanent diversion or a new function, or another app diverting a control that canif doesn't
  have.
- Contested button: another app removes canif's diversion 3 times in 10 s; canif stops taking it back until
  bindings change (for any button). Message in the island.
- The "another app" notice goes away when the other app gives the button back.
- Standard button available: middle, back, forward (the button offers to move the binding).
- Bluetooth without a standard equivalent: a notice, and a message in the island when the binding is created.
