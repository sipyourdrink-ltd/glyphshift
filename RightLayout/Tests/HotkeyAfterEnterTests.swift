import XCTest
import CoreGraphics
@testable import RightLayout

/// In a chat whose text can't be read back, Enter sends the message and leaves the field
/// empty. The hotkey used to retype the word there, together with that Enter, which sent it
/// again in the other layout.
@MainActor
final class HotkeyAfterEnterTests: XCTestCase {
    private static let space: CGKeyCode = 49
    private static let enter: CGKeyCode = 36
    private static let tab: CGKeyCode = 48
    private static let keypadEnter: CGKeyCode = 76
    private static let backTab: CGKeyCode = 50  // Shift-Tab: the mock has one text per key code
    private static let hello: [CGKeyCode] = [12, 13, 14, 15, 16]
    private static let vs: [CGKeyCode] = [9, 1]
    private static let xnj: [CGKeyCode] = [7, 45, 38]
    private static let ghbdtn: [CGKeyCode] = [5, 4, 11, 2, 17, 45]
    /// A letter typed and erased again: the word before it is the last one once more.
    private static let letterErased: [CGKeyCode] = [12, 51]

    private var engine: CorrectionEngine!
    private var restoreSettings: (() -> Void)?

    override func setUp() async throws {
        let settings = SettingsManager.shared
        let saved = (settings.isEnabled, settings.autoSwitchLayout, settings.hotkeyEnabled, settings.manualTriggerMode)
        let (languages, layouts) = (settings.customEnabledLanguages, settings.activeLayouts)
        let (holdEnter, learning) = (settings.holdEnterForCorrection, settings.isLearningEnabled)
        restoreSettings = {
            (settings.isEnabled, settings.autoSwitchLayout, settings.hotkeyEnabled, settings.manualTriggerMode) = saved
            (settings.customEnabledLanguages, settings.activeLayouts) = (languages, layouts)
            (settings.holdEnterForCorrection, settings.isLearningEnabled) = (holdEnter, learning)
        }
        settings.isEnabled = true
        settings.autoSwitchLayout = false  // keeps the machine's input source as it is
        settings.hotkeyEnabled = true
        settings.manualTriggerMode = .doubleTapShift
        settings.customEnabledLanguages = [.english, .russian]
        settings.activeLayouts = ["en": "us", "ru": "russianwin"]
        settings.holdEnterForCorrection = false
        settings.isLearningEnabled = false
        engine = CorrectionEngine(settings: settings)
        _ = await engine.correctText("hello", phraseBuffer: "", expectedLayout: nil)
        await engine.clearHistory()
    }

    override func tearDown() async throws {
        restoreSettings?()
        engine = nil
    }

    /// One thing the user does.
    private enum Step {
        case keys([CGKeyCode])
        /// Lets the monitor finish with the keys so far.
        case pause
        /// Lets the monitor correct the word before.
        case corrected(to: String)
        /// Lets the monitor try to correct the words before, in an app that doesn't take the text.
        case notCorrected(to: String)
        /// Keeps the check of a word waiting for longer than an Enter is held.
        case slowCheck
        /// The field can't be read back from here on.
        case fieldHidden
        case hotkey
    }

    /// Carries out `steps` and returns what each press of the hotkey typed, "" for nothing.
    private func typed(_ steps: [Step], fieldCanBeRead: Bool = false) async throws -> [String] {
        let time = MockTimeProvider()
        let encoder = MockCharacterEncoder()
        encoder.mapping[Self.enter] = "\r"
        encoder.mapping[Self.tab] = "\t"
        encoder.mapping[Self.keypadEnter] = "\u{3}"
        encoder.mapping[Self.backTab] = "\u{19}"
        for (code, letter) in zip(Self.hello + Self.vs + Self.xnj, "hellovsxnj") { encoder.mapping[code] = String(letter) }
        let monitor = EventMonitor(engine: engine, timeProvider: time, charEncoder: encoder)
        monitor.skipPIDCheck = true
        monitor.skipSecureInputCheck = true
        monitor.skipEventPosting = true
        monitor.hidesFieldTextForTesting = !fieldCanBeRead
        let proxy = unsafeBitCast(Int(0), to: CGEventTapProxy.self)
        func send(_ type: CGEventType, _ code: CGKeyCode, flags: CGEventFlags? = nil) {
            let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: code, keyDown: true)!
            if let flags { event.flags = flags }
            _ = monitor.handleEvent(proxy: proxy, type: type, event: event)
            time.advance(by: 0.04)
        }

        var results: [String] = []
        for step in steps {
            switch step {
            case .keys(let codes):
                for code in codes { send(.keyDown, code) }
            case .pause:
                try await Task.sleep(nanoseconds: 800_000_000)
                XCTAssertNil(monitor.lastReplacement, "the word is right and stays")
            case .corrected(let text):
                try await Task.sleep(nanoseconds: 800_000_000)
                XCTAssertEqual(monitor.lastReplacement?.insertedText, text)
            case .notCorrected(let text):
                monitor.failsReplacementsForTesting = true
                try await Task.sleep(nanoseconds: 800_000_000)
                XCTAssertEqual(monitor.lastReplacement?.insertedText, text)
                monitor.failsReplacementsForTesting = false
            case .slowCheck:
                let engine = engine!
                Task.detached { await engine.keepBusy(for: 1.2) }
                try await Task.sleep(nanoseconds: 50_000_000)
            case .fieldHidden:
                monitor.hidesFieldTextForTesting = true
            case .hotkey:
                let before = monitor.lastReplacement
                for _ in 0..<2 {
                    // Left Shift down and up, with the device bit real events carry.
                    send(.flagsChanged, 56, flags: CGEventFlags(rawValue: CGEventFlags.maskShift.rawValue | 0x02))
                    send(.flagsChanged, 56, flags: [])
                }
                try await Task.sleep(nanoseconds: 1_200_000_000)
                let after = monitor.lastReplacement
                let typedNothing = after?.insertedText == before?.insertedText && after?.deletedCount == before?.deletedCount
                results.append(typedNothing ? "" : after?.insertedText ?? "")
            }
        }
        return results
    }

    private func assertNothingTypedAgain(after key: CGKeyCode, line: UInt = #line) async throws {
        let results = try await typed([.keys(Self.hello + [key]), .pause, .hotkey])
        XCTAssertEqual(results, [""], line: line)
    }

    func testEnterIsNotTypedAgainWhereTheTextCannotBeRead() async throws {
        try await assertNothingTypedAgain(after: Self.enter)
    }

    func testHeldEnterIsNotTypedAgainWhereTheTextCannotBeRead() async throws {
        SettingsManager.shared.holdEnterForCorrection = true
        try await assertNothingTypedAgain(after: Self.enter)
    }

    func testTabIsNotTypedAgainWhereTheTextCannotBeRead() async throws {
        try await assertNothingTypedAgain(after: Self.tab)
    }

    func testKeypadEnterAndShiftTabCountAsEnterAndTab() async throws {
        try await assertNothingTypedAgain(after: Self.keypadEnter)
        try await assertNothingTypedAgain(after: Self.backTab)
    }

    /// The second Enter lets the held one through before the word was decided on.
    func testNothingIsTypedAfterAHeldEnterLetThroughEarly() async throws {
        SettingsManager.shared.holdEnterForCorrection = true
        let results = try await typed([.keys(Self.hello + [Self.enter, Self.enter]), .pause, .hotkey])
        XCTAssertEqual(results, [""])
    }

    /// A key that is no Enter itself lets the held one through.
    func testNothingIsTypedAfterAnotherKeyLetsAHeldEnterThrough() async throws {
        SettingsManager.shared.holdEnterForCorrection = true
        for keys in [[Self.space], Self.letterErased] {
            let results = try await typed([.keys(Self.hello + [Self.enter] + keys), .pause, .hotkey])
            XCTAssertEqual(results, [""], "keys \(keys)")
        }
    }

    /// The Enter goes out after half a second, whether the word was decided on or not.
    func testNothingIsTypedAfterAHeldEnterRanOutOfTime() async throws {
        SettingsManager.shared.holdEnterForCorrection = true
        let results = try await typed([
            .slowCheck, .keys(Self.hello + [Self.enter]), .pause, .keys(Self.letterErased), .pause, .hotkey,
        ])
        XCTAssertEqual(results, [""])
    }

    /// The Enter is out and its word is still being checked: the word before it is the last
    /// one remembered.
    func testNothingIsTypedWhileTheWordBeforeAnEnterIsStillChecked() async throws {
        SettingsManager.shared.holdEnterForCorrection = true
        let results = try await typed([
            .keys(Self.hello + [Self.space]), .pause, .slowCheck, .keys(Self.hello + [Self.enter]), .pause, .hotkey,
        ])
        XCTAssertEqual(results, [""])
    }

    /// The Enter comes before the word ended by the space is remembered.
    func testNothingIsTypedAfterASpaceWithEnterOrTabRightBehindIt() async throws {
        for key in [Self.enter, Self.tab] {
            let results = try await typed([.keys(Self.hello + [Self.space, key]), .pause, .keys(Self.letterErased), .hotkey])
            XCTAssertEqual(results, [""], "key \(key)")
        }
    }

    /// "vs" waits for the next word, "xnj" would turn it into "мы", and the field can't be
    /// checked: both stay as typed, and the last word is "xnj".
    func testLastWordIsTheOneAfterAWaitingWord() async throws {
        let sent = try await typed([
            .keys(Self.vs + [Self.space]), .pause, .keys(Self.xnj + [Self.enter]), .pause, .keys(Self.letterErased), .hotkey,
        ])
        XCTAssertEqual(sent, [""])
        let space = try await typed([.keys(Self.vs + [Self.space]), .pause, .keys(Self.xnj + [Self.space]), .pause, .hotkey])
        XCTAssertEqual(space, ["что "])
    }

    /// The app didn't take "мы что": both words stay as typed, and the last one is "xnj".
    func testLastWordAfterTwoWordsThatCouldNotBeReplaced() async throws {
        for (key, text, expected) in [(Self.enter, "\r", ""), (Self.space, " ", "что ")] {
            let results = try await typed([
                .keys(Self.vs + [Self.space]), .pause, .keys(Self.xnj + [key]), .notCorrected(to: "мы что" + text),
                .fieldHidden, .keys(Self.letterErased), .hotkey,
            ], fieldCanBeRead: true)
            XCTAssertEqual(results, [expected], "key \(key)")
        }
    }

    func testNothingIsTypedAfterALetterWasTypedAndErased() async throws {
        for key in [Self.enter, Self.tab] {
            let results = try await typed([.keys(Self.hello + [key]), .pause, .keys(Self.letterErased), .hotkey])
            XCTAssertEqual(results, [""], "key \(key)")
        }
        let space = try await typed([.keys(Self.hello + [Self.space]), .pause, .keys(Self.letterErased), .hotkey])
        XCTAssertEqual(space, ["руддщ "], "no Enter: the word is still converted")
    }

    /// The hotkey converted the word before the Enter: a second press would take that back.
    func testConvertedWordIsNotTakenBackAfterEnterOrTab() async throws {
        for key in [Self.enter, Self.tab, Self.keypadEnter] {
            let results = try await typed([.keys(Self.hello), .hotkey, .keys([key]), .hotkey])
            XCTAssertEqual(results, ["руддщ", ""], "key \(key)")
        }
    }

    /// The same keys without an Enter, and with a word typed after it: the hotkey still works.
    func testHotkeyStillWorksWhereTheTextCannotBeRead() async throws {
        let twice = try await typed([.keys(Self.hello), .hotkey, .hotkey])
        XCTAssertEqual(twice, ["руддщ", "hello"])
        let space = try await typed([.keys(Self.hello + [Self.space]), .pause, .hotkey])
        XCTAssertEqual(space, ["руддщ "])
        let nextLine = try await typed([.keys(Self.hello + [Self.enter]), .pause, .keys(Self.hello), .hotkey, .hotkey])
        XCTAssertEqual(nextLine, ["руддщ", "hello"])
        let nextWord = try await typed([.keys(Self.hello + [Self.enter]), .pause, .keys(Self.hello + [Self.space]), .pause, .hotkey])
        XCTAssertEqual(nextWord, ["руддщ "])
    }

    /// Text that was read back shows what stands behind the word.
    func testWordBeforeAnEnterIsStillConvertedWhereTheTextWasRead() async throws {
        let results = try await typed([.keys(Self.hello + [Self.enter]), .pause, .hotkey], fieldCanBeRead: true)
        XCTAssertEqual(results, ["руддщ\r"])
    }

    /// Converting it back blind would press the Enter behind it.
    func testEnterBehindAConvertedWordIsNotPressedAgain() async throws {
        let results = try await typed([.keys(Self.hello + [Self.enter]), .pause, .hotkey, .fieldHidden, .hotkey], fieldCanBeRead: true)
        XCTAssertEqual(results, ["руддщ\r", ""])
    }

    /// The word was corrected with the Enter or Tab behind it. Taking that back blind would
    /// press the key again.
    func testKeyBehindACorrectedWordIsNotPressedAgain() async throws {
        for (key, text) in [(Self.enter, "\r"), (Self.tab, "\t")] {
            let results = try await typed(
                [.keys(Self.ghbdtn + [key]), .corrected(to: "привет" + text), .fieldHidden, .hotkey], fieldCanBeRead: true)
            XCTAssertEqual(results, [""], "key \(key)")
        }
        let space = try await typed(
            [.keys(Self.ghbdtn + [Self.space]), .corrected(to: "привет "), .fieldHidden, .hotkey], fieldCanBeRead: true)
        XCTAssertEqual(space, ["ghbdtn "], "no Enter: the correction is still taken back")
    }
}

private extension CorrectionEngine {
    func keepBusy(for seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }
}
