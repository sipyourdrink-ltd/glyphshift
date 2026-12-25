<!-- Includes changes from SergeyZh/RightLayout (f9bbdb4), Apache-2.0. Modified for GlyphShift, 2026. -->
# Contributing to GlyphShift

## Setup

Requires Xcode 15.3 or later (Swift 5.10), which needs macOS 14 or later. The app itself runs
on macOS 13.

```bash
git clone https://github.com/sipyourdrink-ltd/glyphshift.git
cd glyphshift
swift build
swift test
```

The language model files are not in the repository, so the tests that need them are skipped
(see the [README](README.md#language-models)). A new test that needs them starts with
`try skipWithoutLanguageModels()`. Some tests switch the Mac's active keyboard layout while they run.

Run the app with `swift run RightLayoutApp`, or with `./scripts/debug_run.sh` to also follow
the debug log. macOS asks for Accessibility access; when the app is started from a terminal,
grant it to the terminal. Quit an installed GlyphShift first.

## Code Style

- Follow the [Swift API Design Guidelines](https://swift.org/documentation/api-design-guidelines/)
- 4 spaces for indentation, lines up to 120 characters
- Use an `actor` for shared mutable state and `@MainActor` for UI code
- Avoid `@unchecked Sendable`; where it is needed, say in a comment why it is safe
- Never log typed text. Use `DecisionLogger.tokenSummary`

## Where Things Are

Paths are relative to `RightLayout/`.

| Path | Contents |
| --- | --- |
| `Sources/Core` | Languages, layouts, dictionaries and the word check |
| `Sources/Engine` | Keyboard events, corrections and per-app behavior |
| `Sources/Services` | Reading and replacing text in other apps |
| `Sources/Personalization` | What the app learns from corrections |
| `Sources/Settings`, `Sources/UI` | Settings and windows |
| `Sources/Resources` | Layout tables, word lists and translations |
| `Tests` | Swift tests |

[docs/how-a-word-is-decided.md](docs/how-a-word-is-decided.md) says where each stage of the word check is
and how to see why a word was decided.
[docs/word-check-algorithm.ru.md](docs/word-check-algorithm.ru.md) describes, in Russian, the word
check of the fork this code took changes from. Its line numbers refer to the fork.

## Changing How Words Are Decided

Settings → Algorithm draws how a typed word is decided and replaced. When you change the
word check, update that page too: its blocks, switches, parameters and the trace of its
test field. `scripts/check_algorithm_page.py` lists the files this covers. If the page
needs no change, say so in the pull request:

```markdown
## Algorithm page

Not needed: only renames a private helper.
```

## Adding a Language

[docs/adding-a-language.md](docs/adding-a-language.md) says what a language needs, the code to change
and the checks to run. [docs/training-models.md](docs/training-models.md) says how to make its word list and
train the models.

## Changing the Interface

- Views are in `Sources/UI`, settings in `Sources/Settings/SettingsManager.swift`
- Add every visible string to the English, Russian and Hebrew `Localizable.strings`; a test compares the three
- Check the change in the running app

## Debugging

```bash
log stream --predicate 'subsystem == "com.sipyourdrink.glyphshift"' --level debug
```

[SECURITY.md](SECURITY.md) lists the debug logs and what they contain.

If the app does not react to typing, check its Accessibility permission first.

Typing must not lag. To profile a release build:

```bash
swift build -c release
xcrun xctrace record --template "Time Profiler" --launch -- .build/release/RightLayoutApp
```

## Pull Requests

1. Fork the repository and create a branch
2. Make the change and add a test that fails without it
3. Run the tests
4. Say in the description what was wrong, what changed and how you checked it

[tests/README.md](tests/README.md) describes the tests and what they change on your Mac.

## Conduct

Be respectful and constructive. Discuss the code, not the person.

## License

By contributing, you agree that your contributions are licensed under the
[Apache License 2.0](LICENSE).
