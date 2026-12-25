<!-- Includes changes from SergeyZh/RightLayout (f9bbdb4), Apache-2.0. Modified for GlyphShift, 2026. -->
# GlyphShift

GlyphShift is a macOS menu bar app that corrects text typed in the wrong keyboard layout: Russian, English and Hebrew. The app processes text on-device.

It is based on [RightLayout](https://github.com/chernistry/RightLayout) and includes changes from [SergeyZh/RightLayout](https://github.com/SergeyZh/RightLayout). The Swift package, modules and folders are still named `RightLayout`.

## Languages

Russian, English and Hebrew work today.
[Adding a language](docs/adding-a-language.md) says what a new one needs and what to change.

## Build and test

The app runs on macOS 13 or later. Building it with Xcode requires Xcode 15.3 or later
(Swift 5.10), which needs macOS 14 or later.

```sh
swift build
swift test
```

Some tests switch the Mac's active keyboard layout while they run.

The Swift executable target is `RightLayoutApp`. The packaging script
`releases/build_release.sh` produces a local `GlyphShift.app` and installer without
publishing. The installed app needs user-granted macOS Accessibility access for live
typing corrections.

## Language models

The word frequency lists, the trigram tables and the Core ML classifier are not in this
repository: their sources are still being documented. The app builds without them, but
recognizes fewer words and has no trigram scoring and no trained classifier. The tests that
need these files are skipped.

[Training the language models](docs/training-models.md) says how to make them, also for a new language.

## Documents

- [SECURITY.md](SECURITY.md): what the app reads, what it stores, how to report a vulnerability
- [CONTRIBUTING.md](CONTRIBUTING.md): how to change the code
- [docs/how-a-word-is-decided.md](docs/how-a-word-is-decided.md): where each stage of the word check is in the code
- [docs/adding-a-language.md](docs/adding-a-language.md): how to add a language people type in
- [docs/training-models.md](docs/training-models.md): how to make the word lists and train the classifier
- [MIGRATION.md](MIGRATION.md): where the source comes from
- [TRADEMARKS.md](TRADEMARKS.md): use of the names

Licensed under the [Apache License 2.0](LICENSE). See [NOTICE](NOTICE).
