import Foundation
import XCTest
@testable import RightLayout

/// How often the engine changes a correctly typed word, and how often it repairs a word
/// typed in the wrong layout. Off by default:
///
///     RightLayout_RUN_BENCH=1 swift test --filter LayoutBenchmarkTests
///
/// Each word goes through `CorrectionEngine.planCorrection` on its own, with the engine
/// reset in between, so words do not influence each other.
///
/// What it leaves out: capitals (words are lowercased), how often a word occurs, the words
/// around it, and every word with anything but its own script's letters inside (mixed
/// scripts, combining marks, hyphens, apostrophes, digits). The figures are about that
/// sample, not about running text. Settings not listed in the code (minimum word length,
/// switched-off blocks, the user dictionary) are whatever the process already has.
///
/// Words are the distinct words of the app's own interface strings (`*.lproj`, under the
/// repository licence). Larger text can be supplied with `RightLayout_BENCH_CORPUS`, a
/// directory holding `en.txt`, `ru.txt` and `he.txt`.
///
/// Optional: `RightLayout_BENCH_SEED` (default 1), `RightLayout_BENCH_WORDS` (correct words
/// per language, default all), `RightLayout_BENCH_REPAIR_WORDS` (per language pair and word
/// length, default 100), both positive, `RightLayout_BENCH_OUT` (a file for one JSON line per word).
///
/// Results depend on the macOS spelling dictionaries and on which language-model files
/// are in the bundle; both are printed with the numbers.
final class LayoutBenchmarkTests: XCTestCase {
    private struct Generator: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }

    private static let languages: [Language] = [.english, .russian, .hebrew]
    private static let layouts = ["en": "us", "ru": "russianwin", "he": "hebrew"]

    func testLayoutBenchmarkIfEnabled() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["RightLayout_RUN_BENCH"] == "1" else {
            throw XCTSkip("Set RightLayout_RUN_BENCH=1 to run the layout benchmark (slow).")
        }
        let seed = environment["RightLayout_BENCH_SEED"].flatMap(UInt64.init) ?? 1
        let correctLimit = try Self.limit("RightLayout_BENCH_WORDS", in: environment) ?? Int.max
        let repairLimit = try Self.limit("RightLayout_BENCH_REPAIR_WORDS", in: environment) ?? 100

        let restore = await MainActor.run { () -> @MainActor () -> Void in
            let settings = SettingsManager.shared
            let saved = (
                settings.isEnabled, settings.customEnabledLanguages, settings.activeLayouts,
                settings.behaviorPreset, settings.standardPathThreshold, settings.fastPathThreshold,
                settings.isLearningEnabled, settings.isVerifierEnabled, settings.isFoundationModelEnabled
            )
            return {
                settings.isEnabled = saved.0
                settings.customEnabledLanguages = saved.1
                settings.activeLayouts = saved.2
                // The preset sets the thresholds, so it goes first.
                settings.behaviorPreset = saved.3
                settings.standardPathThreshold = saved.4
                settings.fastPathThreshold = saved.5
                settings.isLearningEnabled = saved.6
                settings.isVerifierEnabled = saved.7
                settings.isFoundationModelEnabled = saved.8
            }
        }
        addTeardownBlock { await restore() }
        let settings = await MainActor.run { () -> SettingsManager in
            let settings = SettingsManager.shared
            settings.isEnabled = true
            settings.customEnabledLanguages = Set(Self.languages)
            settings.activeLayouts = Self.layouts
            settings.behaviorPreset = .balanced
            settings.standardPathThreshold = 0.70
            settings.fastPathThreshold = 0.95
            settings.isLearningEnabled = false
            settings.isVerifierEnabled = true
            settings.isFoundationModelEnabled = true
            return settings
        }
        let engine = CorrectionEngine(settings: settings)

        var words: [Language: [String]] = [:]
        for language in Self.languages {
            var list = try Self.words(for: language, corpus: environment["RightLayout_BENCH_CORPUS"])
            var generator = Generator(state: seed)
            list.shuffle(using: &generator)
            words[language] = list
        }

        var rows: [[String: Any]] = []
        func output(of typed: String, layout: Language) async -> String {
            await engine.resetSentence()
            await engine.resetCycling()
            let planned = await engine.planCorrection(typed, expectedLayout: layout)
            if case .autoReplace(let candidate) = planned.plan {
                return candidate.replacement
            }
            return typed
        }

        print(await Self.resourceReport(router: engine.router).joined(separator: "\n"))

        print("Wrong changes per 10,000 correctly typed words (95% Wilson interval)")
        for language in Self.languages {
            let sample = (words[language] ?? []).prefix(correctLimit)
            var changed = 0
            for word in sample {
                let result = await output(of: word, layout: language)
                if result != word { changed += 1 }
                rows.append(["kind": "correct", "lang": language.rawValue, "typed": word, "want": word, "out": result])
            }
            print("  \(language.rawValue)  \(Self.wrongChangeRate(changed, of: sample.count))")
        }

        print("Wrong-layout words repaired, % (word language < layout it was typed in; word length)")
        for intended in Self.languages {
            for layout in Self.languages where layout != intended {
                var line = "  \(intended.rawValue)<\(layout.rawValue)"
                var long = (repaired: 0, total: 0)
                for length in 1...5 {
                    let pool = (words[intended] ?? []).filter { min($0.count, 5) == length }
                    var repaired = 0
                    var total = 0
                    for word in pool {
                        if total == repairLimit { break }
                        guard let typed = LayoutMapper.shared.convert(
                            word, from: intended, to: layout, activeLayouts: Self.layouts
                        ), typed != word else { continue }
                        let result = await output(of: typed, layout: layout)
                        total += 1
                        if result == word { repaired += 1 }
                        rows.append([
                            "kind": "repair", "lang": intended.rawValue, "layout": layout.rawValue,
                            "typed": typed, "want": word, "out": result,
                        ])
                    }
                    if length >= 3 {
                        long.repaired += repaired
                        long.total += total
                    }
                    let label = length == 5 ? "5+" : "\(length)"
                    line += "  \(label):\(Self.percentage(repaired, of: total))"
                }
                line += "  3+:\(Self.percentage(long.repaired, of: long.total))"
                print(line)
            }
        }

        if let path = environment["RightLayout_BENCH_OUT"] {
            var data = Data()
            for row in rows {
                data.append(try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys]))
                data.append(10)
            }
            try data.write(to: URL(fileURLWithPath: path))
        }
    }

    private struct BadLimit: Error, CustomStringConvertible {
        let description: String
    }

    /// The word limit set in `name`, or nil when it isn't set.
    private static func limit(_ name: String, in environment: [String: String]) throws -> Int? {
        guard let text = environment[name] else { return nil }
        guard let value = Int(text), value > 0 else {
            throw BadLimit(description: "\(name) must be a positive number of words, not \"\(text)\"")
        }
        return value
    }

    private static func wrongChangeRate(_ changed: Int, of total: Int) -> String {
        guard total > 0 else { return "no words" }
        let interval = wilson(changed, total)
        return String(format: "%.1f [%.1f, %.1f]  (%d of %d)",
                      10_000 * Double(changed) / Double(total),
                      10_000 * interval.low, 10_000 * interval.high,
                      changed, total)
    }

    private static func percentage(_ repaired: Int, of total: Int) -> String {
        guard total > 0 else { return "-(0)" }
        return String(format: "%.1f(%d)", 100 * Double(repaired) / Double(total), total)
    }

    /// What the figures were measured with. A trigram model counts only if `router` loaded it.
    private static func resourceReport(router: ConfidenceRouter) async -> [String] {
        let checker = SystemWordValidator()
        let probes: [Language: String] = [.english: "the", .russian: "это", .hebrew: "של"]
        let classifier = hasResource("LayoutClassifier", "mlmodelc") || hasResource("LayoutClassifier", "mlmodel")
        var lines: [String] = []
        for language in languages {
            let code = language.rawValue
            let trigrams = await router.hasNgramModel(language)
            lines.append(
                "\(code): trigrams \(trigrams), "
                    + "word list \(WordFrequencyModel.shared(code) != nil), "
                    + "spell checker \(checker.confidence(for: probes[language] ?? "", language: language) >= 1)"
            )
        }
        return lines + ["classifier \(classifier). " + ProcessInfo.processInfo.operatingSystemVersionString]
    }

    func testWordLimitsMustBePositive() throws {
        for value in ["-1", "0", "ten"] {
            XCTAssertThrowsError(try Self.limit("LIMIT", in: ["LIMIT": value]), value) { error in
                XCTAssertTrue("\(error)".contains("must be a positive number"), "\(error)")
            }
        }
        XCTAssertEqual(try Self.limit("LIMIT", in: ["LIMIT": "15"]), 15)
        XCTAssertNil(try Self.limit("LIMIT", in: [:]))
    }

    func testNoFigureWithoutWords() {
        XCTAssertEqual(Self.wrongChangeRate(0, of: 0), "no words")
        XCTAssertEqual(Self.percentage(0, of: 0), "-(0)")
    }

    func testResourcesAreReportedForEveryLanguage() async {
        let report = await Self.resourceReport(router: ConfidenceRouter(settings: SettingsManager.shared))
        for language in Self.languages {
            let line = report.first { $0.hasPrefix("\(language.rawValue):") } ?? ""
            for resource in ["trigrams", "word list", "spell checker"] {
                XCTAssertTrue(line.contains(resource), "\(language.rawValue): \(resource) not reported")
            }
        }
    }

    func testATrigramModelThatDidNotLoadIsNotReported() async {
        let router = ConfidenceRouter(settings: SettingsManager.shared) { code in
            throw ModelError.invalidFormat(code)
        }
        let report = await Self.resourceReport(router: router)
        for language in Self.languages {
            let line = report.first { $0.hasPrefix("\(language.rawValue):") } ?? ""
            XCTAssertTrue(line.contains("trigrams false"), line)
        }
    }

    func testATokenWithAnExcludedCharacterIsLeftOutWhole() {
        let text = "foo42 42bar v2.0 foo-bar --verbose don't 'quoted' e\u{301}tude привет/hello (yes) ok, \"fine\""
        XCTAssertEqual(Self.words(in: text, of: .english), ["fine", "ok", "yes"])
        XCTAssertEqual(Self.words(in: "קל־וחומר וכו' ג׳ירפה שלום.", of: .hebrew), ["שלום"])
        // A mark at the edge of a token, also one that has no letter to stand on.
        XCTAssertEqual(Self.words(in: "\u{301}hello \u{301}world (\u{20DD}yes) fine\u{301} .\u{301} ok", of: .english), ["ok"])
    }

    /// The distinct words of the corpus, lowercased, in a stable order.
    private static func words(for language: Language, corpus: String?) throws -> [String] {
        let text: String
        if let corpus {
            let url = URL(fileURLWithPath: corpus).appendingPathComponent("\(language.rawValue).txt")
            text = try String(contentsOf: url, encoding: .utf8)
        } else {
            let url = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Sources/Resources/\(language.rawValue).lproj/Localizable.strings")
            let strings = try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: String])
            text = strings.values.joined(separator: "\n")
        }
        return words(in: text, of: language)
    }

    /// Hyphens and apostrophes: a token with one of these, or a digit, is left out whole.
    private static let leftOut: Set<Character> = ["-", "‐", "‑", "־", "'", "’", "ʼ", "׳"]

    private static let marks: Set<Unicode.GeneralCategory> = [.nonspacingMark, .spacingMark, .enclosingMark]

    private static func words(in text: String, of language: Language) -> [String] {
        var words = Set<String>()
        // By scalars: a combining mark behind a space would go with the space.
        for scalars in text.unicodeScalars.split(whereSeparator: \.properties.isWhitespace) {
            let token = String(scalars)
            if token.contains(where: { $0.isNumber || leftOut.contains($0) }) { continue }
            if scalars.contains(where: { marks.contains($0.properties.generalCategory) }) { continue }
            var word = Substring(token)
            while let first = word.first, !first.isLetter { word = word.dropFirst() }
            while let last = word.last, !last.isLetter { word = word.dropLast() }
            if !word.isEmpty, word.allSatisfy({ isLetter($0, of: language) }) {
                words.insert(word.lowercased())
            }
        }
        return words.sorted()
    }

    private static func isLetter(_ character: Character, of language: Language) -> Bool {
        character.unicodeScalars.allSatisfy { scalar in
            switch language {
            case .english: return (0x41...0x5A).contains(scalar.value) || (0x61...0x7A).contains(scalar.value)
            case .russian: return (0x0410...0x044F).contains(scalar.value) || scalar.value == 0x0401 || scalar.value == 0x0451
            case .hebrew: return (0x05D0...0x05EA).contains(scalar.value)
            }
        }
    }

    private static func hasResource(_ name: String, _ type: String) -> Bool {
        Bundle.rightLayoutResources.url(forResource: name, withExtension: type) != nil
    }

    private static func wilson(_ successes: Int, _ total: Int) -> (low: Double, high: Double) {
        let z = 1.959964
        let n = Double(total)
        let p = Double(successes) / n
        let denominator = 1 + z * z / n
        let centre = p + z * z / (2 * n)
        let spread = z * (p * (1 - p) / n + z * z / (4 * n * n)).squareRoot()
        return (max(0, (centre - spread) / denominator), min(1, (centre + spread) / denominator))
    }
}
