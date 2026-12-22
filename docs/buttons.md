# Buttons: behavior

What the Buttons module does (`Sources/CanifKit/Buttons`): what triggers a binding, and what each action
sends. Recorded by sending mouse buttons and keys at the system level, and listening to everything that
comes out.

## Bindings

- Stored in `buttonBindings` (a JSON array): `id`, `triggerEvent` (`type` keyboard or mouse, `code`,
  `modifiers`, optional `deviceFilter`), `systemShortcutName`, `isEnabled`, `createdAt` (seconds since
  2001), optional `openTarget`.
- Action: the name of an action from the list, a recorded shortcut (`custom::<key>:<flags>` or
  `custom::mouse:<button>:<flags>`), `openTarget`, or empty (no action).
- Mouse button: `code` is the button number (2 wheel, 3 back, 4 forward…).

## What triggers

- A binding that is turned off, or has no action, lets the press through as is.
- A trigger responds if all its modifier keys are held; others can be held as well. With no modifier key, it
  always responds.
- Two bindings on the same button: the one that asks for keys goes before the one that doesn't.
- Drags (button held while the mouse moves) always go through; only the press and the release are taken.

## Recorded shortcut

- Key: the press is sent when the button is pressed, the release when it's released, with exactly the
  shortcut's modifier keys (the ones you're holding aren't added). The original press and release don't go
  through.
- Mouse button: the same, at the pointer's position.
- A bound keyboard key behaves like a button. If it repeats (key held), the shortcut is released and sent
  again on every repeat.

## Actions from the list

- Keyboard shortcuts (Editing, Navigation, Function Keys…): the shortcut's press and release go out
  together, when the button is pressed; releasing the button does nothing. The press carries the shortcut's
  modifier keys; the release carries the ones the system holds at that moment. Measured: Esc, ⌘C, ⌘V, ⌘X,
  ⌘Z, ⇧⌘Z, ⌘A, ⌘F, ⌘B, ⌘I, ⌘U, Back ⌘←, Forward ⌘→, previous tab ⇧⌘←, next tab ⇧⌘→, tab to the left ⌥⌘←,
  tab to the right ⌥⌘→. Also: next app ⌘⇥ and previous app ⇧⌘⇥, ⌘M, ⌘H, ⌥⌘H, next window ⌘`, ⌘W, ⌥⌘W, ⌘Q,
  and for the Finder ⌘N, ⌘⌫, ⇧⌘⌫, ⌘D, ⌘I, ⇧⌘N, ⇧⌘G, ⌘1 to ⌘4; Emoji & Symbols ⌃⌘Space (measured with the
  measuring tool in front: without a menu, it does nothing with these shortcuts).
- Never triggered while measuring (macOS shortcuts): lock screen ⌃⌘Q, log out ⇧⌘Q, force quit ⌥⌘⎋, the shut
  down window. Not measured yet (they change the screen): function keys, Spotlight, spaces, screenshots.
- Shortcuts that System Settings lets you choose (spaces, Spotlight, screenshots, next window) follow the
  user's choice in `com.apple.symbolichotkeys`.
- Mouse buttons (left, right, middle, back, forward): held as long as the button is, at the pointer's
  position each time something is sent; one click at a time (no double-click count). Drags from the original
  button go through as is.
- Modifier keys (⇧, ⌥, ⌃, ⌘, fn): held as long as the button is (one modifier change on press, another on
  release).
- Scrolling roles (Fast Key, Sideways Key, Raw Key): the role is held as long as the button is. The original
  press doesn't go through. On release:
  - if the button wasn't used for anything (no wheel, no drag), its click is replayed (press then release, at
    the pointer's position), even after a long press;
  - after a drag: nothing (drags go through);
  - after the wheel: the original release goes through.
  A wheel notch when the button is already up (lost release) ends the role.
  On a keyboard key: the role is held, the key doesn't go through, nothing is replayed.
- Repeating keyboard key: each repeat ends the action and starts it again, whatever it is (recorded shortcut,
  modifier key, shortcut from the list, mouse button, "Open…", which launches again every time).
- Keyboard key bound to a one-shot action (shortcut from the list, "Open…"): its release goes through. For a
  mouse button, or a held action, it doesn't.

## "Open…"

- Launched once, on press (and again on every repeat of a key). The original press doesn't go through.
- Script: launched from `/`, with canif's environment. Arguments are separated by spaces; double quotes
  group, a backslash keeps the next character as is (`a\ b` → `a b`, `"c\"d"` → `c"d`), single quotes stay
  ordinary characters, and `""` doesn't give an empty argument.
- App: opened with its arguments (split the same way).
