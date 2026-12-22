# canif

A Mac app that brings small tools together around the notch: music, calendar, dictation, a shelf for files, volume, mouse. Everything lives in a black island attached to the notch, and opens with a click. (*Canif* is French for pocketknife.)

https://github.com/user-attachments/assets/a5b0c76b-56de-45ee-adb3-27cd2249bfcd

## What it does

- **Music.** The current track, its artwork and a waveform. Click to open the controls.
- **Calendar.** Your next event with a countdown, a month grid where you can pick any day, the weather on empty days, and a heads-up when it's time to leave.
- **Claude Code.** Sessions that are working, waiting for you or done, how much context each one uses, and your plan limits.
- **Alerts.** Bluetooth headphones and speakers, charging, low battery, Low Power Mode, Focus.
- **Volume and Brightness.** A bar in the island that can replace the macOS display.
- **File Shelf.** Drag files onto the island to keep them at hand until you drop them somewhere else.
- **Dictation.** Hold a key, speak, release: the text is pasted into the active app. Everything runs on your Mac. This is all of [Murmure](https://github.com/fil-dum/murmure), built into canif.
- **Color Picker.** One shortcut, one click: the color code is copied.
- **Keep Awake.** For 30 minutes, 1 hour, 2 hours, or with no limit.
- **Scrolling.** Smooth scrolling for an ordinary mouse wheel, with per-app settings.
- **Buttons.** One action per mouse button or key, including the special buttons on Logitech mice.

![Claude Code and music, open in the island](design/apercu.png)

Turn each tool on or off and adjust it in the settings. The interface follows your Mac's language, in English or French.

## Requirements

- A Mac with Apple silicon.
- macOS 26 or later.
- No notch needed: on a display without one, the island becomes a pill at the top of the screen.

## Installation

1. Download `Canif.zip` from the **Releases** section of this repository and unzip it.
2. Drag `Canif` to your Applications folder, then open it.
3. macOS blocks the first launch because the app isn't notarized by Apple (that requires a paid developer account). In System Settings > Privacy & Security, scroll down to the message about Canif and click **Open Anyway**.
4. canif has no Dock icon: open its settings from the menu bar.

If step 3 shows nothing, this command removes the block:

```bash
xattr -dr com.apple.quarantine /Applications/Canif.app
```

After that, canif checks for a new version once a day. It installs on its own while you're away from your Mac, after its signature is verified. If you'd rather install updates with a click, change this in Settings > About.

You don't need Murmure alongside canif, which includes the same dictation.

## Permissions

canif only asks for what your active tools need. You can refuse everything: only the tool concerned stops working.

| Permission | What it's for |
|---|---|
| Accessibility | Shortcuts, volume and brightness keys, scrolling, buttons, pasting dictated text |
| Input Monitoring | Special buttons on Logitech mice |
| Microphone | Dictation |
| System audio | The waveform that follows the music; nothing is recorded |
| Calendar | Events in the island |
| Location | Weather and travel time |
| Automation of Music | Marking the current song as a favorite, changing the play order (shuffle, repeat) |

## Privacy

No account, no tracking, no analytics. Dictation audio and text stay on your Mac. canif only goes online to:

- check for a new version on GitHub, once a day;
- get the weather, if it's on: [Open-Meteo](https://open-meteo.com) receives a location rounded to about 10 km (6 miles);
- get travel time, if departure alerts are on: Apple Maps calculates the route;
- download the dictation model you choose, once.

The Claude module adds hooks to `~/.claude/settings.json` when you click Connect, and removes them when you click Disconnect. It gets your plan limits from the `claude` command already installed on your Mac. To show how much context is used, it reads each session's file on your Mac and keeps only the token count: nothing from the conversation is stored or sent.

## Building from source

You need Apple's command line tools (`xcode-select --install`) or Xcode. Dictation and the island come from the Murmure repository, which you clone next to this one:

```bash
git clone https://github.com/fil-dum/murmure.git
git clone https://github.com/fil-dum/canif.git
cd canif
scripts/bundle.sh release
```

The app is assembled in `build/Canif.app`. The script signs it with the "Canif Dev" identity if it's in your keychain, and with an ad hoc signature otherwise: in that case, macOS asks for Accessibility again after every build, and built-in updates don't work.

Run the tests with `scripts/test.sh`. Mouse behavior is described in detail in the documents on [scrolling](docs/scrolling.md), [buttons](docs/buttons.md) and [Logitech mice](docs/logitech.md).

## Contributing

Ideas, bug reports and pull requests are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) explains how to set up the project, and issues labeled [good first issue](https://github.com/fil-dum/canif/labels/good%20first%20issue) are a good place to start. Most code comments are in French; new ones can be in English.

## Known limitations

- This is a personal project, provided as is.
- The current track, brightness and the lock screen rely on macOS features that Apple doesn't document: a system update can break them.
- When AirPods connect, the macOS notification appears at the same time as canif's.

## Credits

- The Scrolling and Buttons modules are inspired by [Mos](https://github.com/Caldis/Mos), by Caldis. Their code was written for canif.
- Transcription: [FluidAudio](https://github.com/FluidInference/FluidAudio) and [WhisperKit](https://github.com/argmaxinc/WhisperKit).
- Weather: [Open-Meteo](https://open-meteo.com), CC BY 4.0.

canif is not affiliated with Apple, Anthropic or Logitech.

## License

MIT. See [LICENSE](LICENSE). The components listed above have their own licenses, included with the app in `Contents/Resources/LICENCES.txt`.
