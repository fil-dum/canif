# Contributing to canif

Thanks for wanting to help. Bug reports, fixes, features and documentation are all welcome.

## Before you start

- **Small fix?** Open a pull request directly.
- **New feature or visible change?** Open an issue first, so we can agree on it before you spend time on it.
- **Looking for something to do?** Pick an issue labeled `good first issue` and leave a comment to say you're on it.

## Set up

You need a Mac with Apple silicon, macOS 26 or later, and either Xcode or Apple's command line tools (`xcode-select --install`). canif uses two libraries from [Murmure](https://github.com/fil-dum/murmure), so clone both side by side:

```bash
git clone https://github.com/fil-dum/murmure.git
git clone https://github.com/fil-dum/canif.git
cd canif
scripts/test.sh             # runs the tests
scripts/bundle.sh debug     # builds build/Canif.app
open build/Canif.app
```

Use the scripts rather than plain `swift build`: without Xcode, they pick the right SDK.

Without a signing certificate of your own, the app gets an ad hoc signature, and macOS asks for Accessibility again after every build. Quit any other copy of canif or Murmure first: they would share the same notch and the same keys.

## Where things are

| Folder | What's in it |
|---|---|
| `Sources/Canif` | The app: modules, settings, menu bar |
| `Sources/Canif/Modules` | One folder per tool, listed in `Modules.swift` |
| `Sources/CanifKit` | The logic behind each tool, and what it draws in the island (`Island`) |
| `Sources/ClaudeSignal` | The small command that Claude Code's hooks call |
| `Tests/CanifKitTests` | The tests |
| `docs` | How [scrolling](docs/scrolling.md), [buttons](docs/buttons.md) and [Logitech mice](docs/logitech.md) behave, in detail |
| `../murmure/Sources/IslandKit` | The island itself: shape, opening, animations |
| `../murmure/Sources/MurmureUI` | Dictation, and the look of the settings window |

A change to the island or to dictation goes to the Murmure repository.

To add a tool, implement `CanifModule` (`Sources/CanifKit/Modules`) and add it to both `all()` and `groups` in `Modules.swift`. `PipetteModule.swift`, the Color Picker, is a short example.

## Guidelines

- **Language.** Most existing comments are in French. Write yours in English.
- **Text in the app.** Everything users read goes through `tr("French", "English")`. If you don't speak French, put the English text in both places and say so in the pull request: we'll add the French.
- **Looks.** Black island, monochrome settings, native controls. canif makes no sounds.
- **The island at rest.** Nothing is drawn in the space of the notch itself. `IslandRestSpaceTests` checks this.
- **Privacy.** No analytics, no account. A feature that goes online must be optional and listed in the README.
- **Dependencies.** Please ask before adding one.
- **Code.** Follow the style of the file you're in, and keep each pull request to one subject.

To look at the island without setting up each situation, draw the samples to a folder:

```bash
build/Canif.app/Contents/MacOS/Canif --snapshot /tmp/canif
```

## Pull requests

1. Fork the repository and create a branch.
2. Add tests when you change logic in `CanifKit`, and run `scripts/test.sh`.
3. Describe what changes for the user and how you tried it. For anything visible, add a screenshot.

AI tools are fine (canif is built with one), as long as you've read, understood and tried what you submit.

The `main` branch only receives new code when a version comes out, plus accepted pull requests. If your change overlaps with unreleased work, we'll sort it out on our side. Accepted changes ship in the next version.

## Reporting a bug

Include your macOS version, your Mac model, canif's version (Settings > About), what you did, what you expected and what happened. For a mouse problem, add the mouse's model and whether it uses Bluetooth or a receiver.

## License

canif is under the [MIT license](LICENSE). By contributing, you agree that your contribution is under the same license.
