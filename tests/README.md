# GlyphShift Test Infrastructure

This project has **two test layers** that serve different purposes:

## 1. Swift Unit Tests (`RightLayout/Tests/`)

**Purpose**: Fast tests for core logic components. Some of them switch the Mac's active keyboard layout while they run.

**Run with**:
```bash
swift test  # Run all
swift test --filter CyclingTests       # Run specific test class
```

**Contains**:
- `CorrectionEngineTests.swift` - Core correction logic
- `LayoutMapperTests.swift` - Layout conversion mapping
- `CyclingTests.swift` - Alt hotkey cycling logic
- `PersonalizationTests.swift` - Learning system
- `AltHotkeyComprehensiveTests.swift` - Comprehensive Alt key mechanism tests
- 35+ other unit/integration test files

**When to use**: For fast iteration during development. No UI dependencies.

---

## 2. Python E2E Tests (`tests/`)

**`tests/run_tests.py` and `tests/run_repl_tests.py` do not work in this repository.** Both start
`.build/debug/RightLayout`, but the executable target is `RightLayoutApp`. `run_tests.py` also needs
`scripts/switch_layout`, which nothing here builds, and a run of all categories calls functions
that are not defined.

**Do not expect a failed run to leave your Mac as it was.** Depending on how far they get:
- `run_tests.py` force-kills a running GlyphShift and every process whose command line contains
  `RightLayout`, for example an editor opened on a file in this repository.
- It overwrites the clipboard and does not restore it.
- It switches the keyboard layout and changes the enabled input sources. When the app fails to
  start, the input sources are not restored.
- It overwrites the active-layout setting of GlyphShift and does not restore it.
- `run_repl_tests.py` force-kills every process whose command line contains `RightLayout`.

`scripts/e2e_test.sh` is a separate script for one conversion in TextEdit. It needs
[cliclick](https://github.com/BlueM/cliclick) (`brew install cliclick`). It closes every open
TextEdit document without saving it and replaces the clipboard contents.

---

## Test Data (`tests/test_cases.json`)

The Swift test `AltHotkeyComprehensiveTests` reads the `single_words` category. The other
categories were written for `run_tests.py`.

## Adding New Tests

Add a Swift test file to `RightLayout/Tests/`.
