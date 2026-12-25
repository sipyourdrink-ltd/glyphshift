import XCTest
@testable import RightLayout

/// A correctly typed word must not be swapped for something that is not a word in any
/// layout ("recolor" → "кусщдщк", "дамп" → "ךכהע"), while words typed in the wrong
/// layout are still repaired, including words no list has.
final class NonWordReplacementTests: XCTestCase {
    private var engine: CorrectionEngine!
    private var originalLanguages: Set<Language>?
    private var originalLayouts: [String: String] = [:]
    private var originalPreset: SettingsManager.BehaviorPreset?
    private var originalLearning = false
    private var originalMinimumLength = 0
    private var originalPipeline = DecisionPipelineSettings.default
    private var originalEnabled = true
    private var originalStandardThreshold = 0.0
    private var originalFastThreshold = 0.0

    @MainActor
    override func setUp() async throws {
        let settings = SettingsManager.shared
        originalEnabled = settings.isEnabled
        originalStandardThreshold = settings.standardPathThreshold
        originalFastThreshold = settings.fastPathThreshold
        settings.isEnabled = true
        originalLanguages = settings.customEnabledLanguages
        originalLayouts = settings.activeLayouts
        originalPreset = settings.behaviorPreset
        originalLearning = settings.isLearningEnabled
        originalMinimumLength = settings.minAutoCorrectWordLength
        originalPipeline = settings.decisionPipeline
        settings.customEnabledLanguages = [.english, .russian, .hebrew]
        settings.activeLayouts = ["en": "us", "ru": "russianwin", "he": "hebrew"]
        settings.behaviorPreset = .balanced
        settings.isLearningEnabled = false
        settings.decisionPipeline = .default
        engine = CorrectionEngine(settings: settings)
    }

    @MainActor
    override func tearDown() async throws {
        let settings = SettingsManager.shared
        settings.customEnabledLanguages = originalLanguages
        settings.activeLayouts = originalLayouts
        // The preset sets the thresholds, so it goes first.
        if let originalPreset { settings.behaviorPreset = originalPreset }
        settings.standardPathThreshold = originalStandardThreshold
        settings.fastPathThreshold = originalFastThreshold
        settings.isEnabled = originalEnabled
        settings.isLearningEnabled = originalLearning
        settings.minAutoCorrectWordLength = originalMinimumLength
        settings.decisionPipeline = originalPipeline
        await UserDictionary.shared.clearAll()
        engine = nil
    }

    private func output(of typed: String, layout: Language) async -> String {
        await engine.resetSentence()
        await engine.resetCycling()
        let planned = await engine.planCorrection(typed, expectedLayout: layout)
        if case .autoReplace(let candidate) = planned.plan {
            return candidate.replacement
        }
        return typed
    }

    private func assertKept(_ words: [(String, Language)], file: StaticString = #filePath, line: UInt = #line) async {
        for (word, layout) in words {
            let result = await output(of: word, layout: layout)
            XCTAssertEqual(result, word, "\(word) was changed", file: file, line: line)
        }
    }

    private func assertRepaired(
        _ words: [(String, Language, String)],
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        for (typed, layout, want) in words {
            let result = await output(of: typed, layout: layout)
            XCTAssertEqual(result, want, "\(typed) was not repaired", file: file, line: line)
        }
    }

    /// The language-model files are not part of the repository, and telling an implausible
    /// word from a plausible one needs them.
    private func skipWithoutTrigramModels(_ languages: String...) throws {
        for language in languages.isEmpty ? ["en", "ru", "he"] : languages {
            try XCTSkipIf(!loadsTrigramModel(language), "needs the \(language) trigram model")
        }
    }

    /// A model file can be there and still not load.
    private func loadsTrigramModel(_ language: String) -> Bool {
        (try? NgramLanguageModel.loadLanguage(language)) != nil
    }

    private func makeRouter() -> ConfidenceRouter {
        ConfidenceRouter(settings: SettingsManager.shared)
    }

    /// A router with both sides of every trigram comparison scored the same, whose word
    /// validator knows only the given words. Entries with a mark in them ("tl;dr", "עמ׳")
    /// are still looked up in the bundled lists.
    private func makeRouter(
        knowing words: [Language: Set<String>],
        models: Set<String> = ["en", "ru", "he"]
    ) -> ConfidenceRouter {
        ConfidenceRouter(
            settings: SettingsManager.shared,
            loadNgramModel: { code in
                guard models.contains(code) else { throw ModelError.resourceNotFound(code) }
                return NgramLanguageModel(logProbs: [:])
            },
            wordValidator: MockWordValidator(validWords: words)
        )
    }

    /// With one model there is nothing to compare, so the look of the result decides.
    func testTheLookDecidesWhenOneOfTheTwoModelsIsMissing() async {
        for (models, want) in [(Set(["en"]), true), (["ru"], true), (["en", "ru"], false)] {
            let router = makeRouter(knowing: [.russian: ["вщсвшк"]], models: models)
            let term = await router.allowsReplacement(of: "вщсвшк", with: "docdir", in: .english)
            XCTAssertEqual(term, want, "\(models)")
            let fragments = await router.allowsReplacement(of: "виджета", with: "dbl;tnf", in: .english)
            XCTAssertFalse(fragments, "\(models)")
        }
    }

    /// A word of its own language is not replaced for reading less like it.
    func testAKnownTypedWordIsNotReplacedByAnUnlistedOne() async throws {
        try skipWithoutTrigramModels("en", "ru")
        for (known, want) in [(Set<String>(), true), (["вщсвшк"], false)] {
            let router = ConfidenceRouter(
                settings: SettingsManager.shared, wordValidator: MockWordValidator(validWords: [.russian: known])
            )
            let allowed = await router.allowsReplacement(of: "вщсвшк", with: "docdir", in: .english)
            XCTAssertEqual(allowed, want, "\(known)")
        }
    }

    func testJoinedFragmentsAreNotAWord() async {
        // The pieces pass on their own; together they are not a word.
        let router = makeRouter(knowing: [.english: ["hello", "the", "and", "dbl", "tnf"], .hebrew: ["שי", "הד"]])
        for (typed, replacement, target) in [
            ("hello", "the42and", Language.english),
            ("еру42фтв", "the42and", .english),
            ("hello", "the.and", .english),
            ("виджета", "dbl;tnf", .english),
            ("hello", "שי,/הד", .hebrew),
        ] {
            let allowed = await router.allowsReplacement(of: typed, with: replacement, in: target)
            XCTAssertFalse(allowed, replacement)
        }
    }

    func testKnownWordsAroundASentenceMarkAreAllowed() async {
        let router = makeRouter(knowing: [.russian: ["привет", "как"]])
        for replacement in ["привет!как", "привет?как", "привет.как", "привет,как"] {
            let allowed = await router.allowsReplacement(of: "ghbdtn!rfr", with: replacement, in: .russian)
            XCTAssertTrue(allowed, replacement)
        }
        let unknown = await router.allowsReplacement(of: "ghbdtn!rfr", with: "привет!кфк", in: .russian)
        XCTAssertFalse(unknown)
    }

    /// Short pieces are in the lists, so a letter that turned into a comma must not pass.
    func testASentenceMarkThatTookALettersPlaceIsNotAllowed() async {
        let router = makeRouter(knowing: [.english: ["oh", "c"]])
        let allowed = await router.allowsReplacement(of: "щрбс", with: "oh,c", in: .english)
        XCTAssertFalse(allowed)
    }

    /// The lists have single letters, so "n'u" would pass as two words.
    func testSingleLettersWithMarksAreNotAWord() async {
        let router = makeRouter(knowing: [.english: ["n", "u", "g", "i", "m", "e", "s"], .hebrew: ["ג", "ד", "ר"]])
        for (typed, replacement, target) in [
            ("тэг", "n'u", Language.english), ("гб", "u,", .english), ("пб", "g,", .english), ("wd", "׳ג", .hebrew),
            ("d-s", "ג-ד", .hebrew), ("dws", "ג'ד", .hebrew), ("d\"s\"r", "ג\"ד\"ר", .hebrew),
            ("гюпю", "u.g.", .english), ("Гюпю", "U.g.", .english), ("люк", "k.r", .english), ("Ию", "B.", .english),
            ("люлю", "k.k.", .english), ("ТюЗ", "N.P", .english), ("А.С.", "A.S.", .english), ("ПРюДАю", "GH.LF.", .english),
            ("ТюЗ.", "N.P.", .english), ("ТюЗ.", "N.P/", .english), ("ЛЮЛЮ", "K.K.", .english),
            ("ГюЛю", "U.K..", .english), ("PץSץ", "П.С.", .russian),
        ] {
            let allowed = await router.allowsReplacement(of: typed, with: replacement, in: target)
            XCTAssertFalse(allowed, replacement)
        }
        for (typed, replacement, target) in [
            ("Шэь", "I'm", Language.english), ("Шэв", "I'd", .english), ("Ш,", "I,", .english),
            ("dw", "ג'", .hebrew), ("s\"r", "ד\"ר", .hebrew),
            ("уюпю", "e.g.", .english), ("шюую", "i.e.", .english), ("ГюЫю", "U.S.", .english), ("зюь", "p.m", .english),
            ("ЗюЫю", "P.S.", .english), ("ГюЛю", "U.K.", .english), ("ОюКюКю", "J.R.R.", .english), ("ЭЗюЫюЭ", "\"P.S.\"", .english),
            ("ГюЫюФ", "U.S.A", .english), ("зюыю", "p.s.", .english), ("фюлюфю", "a.k.a.", .english),
            ("зюзюыю", "p.p.s.", .english), ("тюию", "n.b.", .english), ("кюшюзю", "r.i.p.", .english), ("UץKץ", "U.K.", .english),
            ("Эуюпю", "\"e.g.", .english), ("хуюпю", "[e.g.", .english), ("ЭГюЫюЭ", "\"U.S.\"", .english),
        ] {
            let allowed = await router.allowsReplacement(of: typed, with: replacement, in: target)
            XCTAssertTrue(allowed, replacement)
        }
    }

    /// The same holds for each word around a separator, apart from one-letter words.
    func testSingleLettersAroundASeparatorAreNotWords() async {
        let router = makeRouter(knowing: [
            .english: ["n", "u", "g", "i", "hello"], .russian: ["а", "з", "как"], .hebrew: ["ג", "שלום"],
        ])
        for (typed, replacement, target) in [
            ("гб", "u,", Language.english), ("пб", "g,", .english), ("т!г", "n!u", .english),
            ("руддщ!г", "hello!u", .english), ("p!rfr", "з!как", .russian), ("d,", "ג,", .hebrew),
        ] {
            let allowed = await router.allowsReplacement(of: typed, with: replacement, in: target)
            XCTAssertFalse(allowed, replacement)
        }
        for (typed, replacement, target) in [
            ("Ш!", "I!", Language.english), ("f!rfr", "а!как", .russian), ("dw!akuo", "ג'!שלום", .hebrew),
        ] {
            let allowed = await router.allowsReplacement(of: typed, with: replacement, in: target)
            XCTAssertTrue(allowed, replacement)
        }
    }

    func testHeldEnterDoesNotMakeSingleLettersAroundAMark() async throws {
        try skipWithoutTrigramModels("en", "ru")
        // With the spell checker on, nothing is proposed for these letters.
        await MainActor.run {
            SettingsManager.shared.setDecisionComponent(.systemSpellChecker, enabled: false)
            SettingsManager.shared.minAutoCorrectWordLength = 18
        }
        _ = await engine.planCorrection("т!г", expectedLayout: .russian)
        let automatic = await engine.applyPendingSuggestion(askedByUser: false)
        XCTAssertNil(automatic?.corrected)
    }

    /// The pieces of an abbreviation read in another layout can be listed words.
    func testHebrewAbbreviationsAreNotTurnedIntoNonWords() async {
        let router = makeRouter(knowing: [.english: ["be", "me", "m", "so", "y"], .russian: ["фор", "с"]])
        for (typed, replacement, target) in [
            ("בע״מ", "be״m", Language.english), ("מע\"מ", "me\"m", .english), ("שו״ת", "So״Y", .english),
            ("אחה״צ", "фор״с", .russian), ("ג׳יפ", "d׳hp", .english),
        ] {
            let allowed = await router.allowsReplacement(of: typed, with: replacement, in: target)
            XCTAssertFalse(allowed, replacement)
        }
        await assertKept(["בע״מ", "בע\"מ", "מע״מ", "מע\"מ", "תשפ״א", "בס״ד", "שו״ת", "אחה״צ"].map { ($0, .hebrew) })
    }

    /// No bundled list has "d", "ll", "ve" or "ка", so the word before them decides.
    func testEndingsThatAreNoWordsOfTheirOwnAreAllowed() async {
        let router = makeRouter(knowing: [.english: ["i", "u", "it", "they", "might"], .russian: ["ну"]])
        for (typed, replacement, target) in [
            ("Шэв", "I'd", Language.english), ("Шэв!", "I'd!", .english), ("Шэдд", "I'll", .english),
            ("шеэдд", "it'll", .english), ("шеэдд", "it’ll", .english), ("ЕРУНЭВ", "THEY'D", .english),
            ("ьшпреэму", "might've", .english), ("ye-rf", "ну-ка", .russian),
        ] {
            let allowed = await router.allowsReplacement(of: typed, with: replacement, in: target)
            XCTAssertTrue(allowed, replacement)
        }
        for (typed, replacement, target) in [
            ("гэдд", "u'll", Language.english), ("йцэдд", "qw'll", .english), ("эдд", "'ll", .english),
            ("wd-rf", "цв-ка", .russian),
        ] {
            let allowed = await router.allowsReplacement(of: typed, with: replacement, in: target)
            XCTAssertFalse(allowed, replacement)
        }
    }

    /// Whether "it'll" or "they'll" is proposed at all depends on the model files.
    func testHeldEnterRepairsContractionsWithoutTheSpellChecker() async throws {
        await MainActor.run { SettingsManager.shared.setDecisionComponent(.systemSpellChecker, enabled: false) }
        let hasModels = loadsTrigramModel("en")
        let others = hasModels
            ? [("ерунэдд", Language.russian, "they'll"), ("ye-rf", .english, "ну-ка")]
            : [("шеэдд", Language.russian, "it'll")]
        for (typed, layout, want) in [("Шэв", Language.russian, "I'd"), ("Шэв!", .russian, "I'd!")] + others {
            await engine.resetSentence()
            await engine.resetCycling()
            let planned = await engine.planCorrection(typed, expectedLayout: layout)
            let held = await engine.applyPendingSuggestion(askedByUser: false)
            XCTAssertEqual(planned.result.corrected ?? held?.corrected, want)
        }
    }

    func testDigitsBehindTheLettersDoNotMatterWithoutTheTrigramModels() async {
        await MainActor.run { SettingsManager.shared.setDecisionComponent(.trigramModel, enabled: false) }
        let router = makeRouter(knowing: [:])
        for (typed, replacement, want) in [("знерщт3", "python3", true), ("еру42фтв", "the42and", false)] {
            let allowed = await router.allowsReplacement(of: typed, with: replacement, in: .english)
            XCTAssertEqual(allowed, want, replacement)
        }
    }

    func testDottedAbbreviationsAreRepaired() async throws {
        try skipWithoutTrigramModels("en", "ru")
        await assertRepaired([("уюпю", .russian, "e.g."), ("шюую", .russian, "i.e."), ("ГюЫю", .russian, "U.S.")])
        await assertRepaired([("ЗюЫю", .russian, "P.S."), ("ГюЛю", .russian, "U.K."), ("КюШюЗю", .russian, "R.I.P."), ("зюыю", .russian, "p.s.")])
        await assertRepaired([("Эуюпю", .russian, "\"e.g."), ("хуюпю", .russian, "[e.g."), ("ЭГюЫю", .russian, "\"U.S.")])
    }

    func testRussianAbbreviationsAreNotTurnedIntoSingleLetters() async throws {
        try skipWithoutTrigramModels("en", "ru")
        await assertKept([("тэг", .russian), ("гб", .russian), ("тб", .russian), ("пб", .russian)])
        await assertKept([("люлю", .russian), ("Люлю", .russian), ("сюсю", .russian), ("ТюЗ", .russian)])
    }

    func testKnownWordsAroundASeparatorTypedAsItselfAreAllowed() async {
        let router = makeRouter(knowing: [.russian: ["привет", "как"], .english: ["hello", "world", "dbl", "tnf"]])
        for (typed, replacement, target) in [
            ("ghbdtn…rfr", "привет…как", Language.russian),
            ("ghbdtn—rfr", "привет—как", .russian),
            ("руддщ🙂цщкдв", "hello🙂world", .english),
            ("יקךךם;׳םרךג", "hello;world", .english),
        ] {
            let allowed = await router.allowsReplacement(of: typed, with: replacement, in: target)
            XCTAssertTrue(allowed, replacement)
        }
        // The ";" took the place of a letter here.
        let cut = await router.allowsReplacement(of: "виджета", with: "dbl;tnf", in: .english)
        XCTAssertFalse(cut)
    }

    /// Each word is looked up in its own language; one that stays as typed is not looked up.
    func testWordsOfTwoLanguagesAreAllowed() async {
        let router = makeRouter(knowing: [.russian: ["привет"], .hebrew: ["שלום"], .english: ["hello"]])
        for (typed, replacement, target) in [
            ("ghbdtn-akuo", "привет-שלום", Language.russian),
            ("ghbdtn-akuo", "привет-שלום", .hebrew),
            ("hello-ghbdtn", "hello-привет", .russian),
            ("docdir!ghbdtn", "docdir!привет", .russian),
        ] {
            let allowed = await router.allowsReplacement(of: typed, with: replacement, in: target)
            XCTAssertTrue(allowed, replacement)
        }
        for (typed, replacement) in [
            ("ghbdtn-akup", "привет-שלופ"),  // the second is not a word
            ("ghbdtnakuo", "приветשלום"),  // nothing between them
            ("ghbdtnwakuo", "привет׳שלום"),  // the mark took a letter's place
        ] {
            let allowed = await router.allowsReplacement(of: typed, with: replacement, in: .russian)
            XCTAssertFalse(allowed, replacement)
        }
    }

    /// The hyphen is not part of the one-letter word next to it.
    func testASingleLetterWordBesideAWordOfAnotherLanguageIsAllowed() async {
        let router = makeRouter(knowing: [.russian: ["а"], .hebrew: ["שלום", "ג"], .english: ["i", "n"]])
        for (typed, replacement, target) in [
            ("Ш-akuo", "I-שלום", Language.english),
            ("Ш-akuo", "I-שלום", .hebrew),
            ("f-akuo", "а-שלום", .hebrew),
            ("akuo-Ш", "שלום-I", .hebrew),
        ] {
            let allowed = await router.allowsReplacement(of: typed, with: replacement, in: target)
            XCTAssertTrue(allowed, replacement)
        }
        for (typed, replacement) in [("т-akuo", "n-שלום"), ("d-руддщ", "ג-hello")] {
            let allowed = await router.allowsReplacement(of: typed, with: replacement, in: .hebrew)
            XCTAssertFalse(allowed, replacement)
        }
    }

    /// Every word is known here, so only the letters decide.
    func testAWordOutsideOneAlphabetIsNotAllowed() async {
        let router = ConfidenceRouter(
            settings: SettingsManager.shared,
            loadNgramModel: { _ in NgramLanguageModel(logProbs: [:]) },
            wordValidator: WaitingValidator(confidence: 1, isWaiting: false)
        )
        for (typed, replacement, target) in [
            ("ghbdtn\u{301}", "привеn\u{301}", Language.russian),
            ("ghbdñ", "привñ", .russian),
            ("יקךךם;׳םרךג", "helloÚworld", .english),
            ("ghbdtn rfr\u{301}", "привет каr\u{301}", .russian),
            (";;", "ÚÚ", .english),  // no letter from any of the alphabets
        ] {
            let allowed = await router.allowsReplacement(of: typed, with: replacement, in: target)
            XCTAssertFalse(allowed, replacement)
        }
        for (typed, replacement, target) in [
            ("`krf", "ёлка", Language.russian),
            ("to`", "еще\u{308}", .russian),
            ("café-ghbdtn", "café-привет", .russian),  // the first word stays as typed
        ] {
            let allowed = await router.allowsReplacement(of: typed, with: replacement, in: target)
            XCTAssertTrue(allowed, replacement)
        }
    }

    func testWordsOfTwoLanguagesAreRepaired() async throws {
        try skipWithoutTrigramModels()
        await assertRepaired([("ghbdtn-akuo", .english, "привет-שלום")])
        await assertKept([("ghbdtn\u{301}", .english)])
    }

    /// "עמ׳" is in the Hebrew frequency list with its geresh; its two letters alone are not.
    func testAListEntryWithItsMarkIsAWord() async throws {
        try XCTSkipIf(WordFrequencyModel.shared("he") == nil, "No Hebrew word list")
        let router = makeRouter(knowing: [:])
        for (typed, replacement) in [("gnw", "עמ׳"), ("gnw.", "עמ׳."), ("«gnw»", "«עמ׳»")] {
            let allowed = await router.allowsReplacement(of: typed, with: replacement, in: .hebrew)
            XCTAssertTrue(allowed, replacement)
        }
    }

    /// The same entry typed correctly is a known word, whichever Hebrew layout typed its mark.
    func testAListEntryWithItsMarkIsNotChanged() async throws {
        try skipWithoutTrigramModels("en", "he")
        try XCTSkipIf(WordFrequencyModel.shared("he") == nil, "No Hebrew word list")
        await MainActor.run { SettingsManager.shared.setDecisionComponent(.systemSpellChecker, enabled: false) }
        let router = makeRouter()
        for (typed, replacement) in [
            ("עמ׳", "gnw"), ("מס׳", "nxw"), ("עמ'", "gnw"), ("מס'", "nxw"), ("עמ׳.", "gnw."),
            ("«עמ׳»", "«gnw»"), ("(מס׳)", "(nxw)"), ("\"עמ׳\"", "\"gnw\""),
        ] {
            let allowed = await router.allowsReplacement(of: typed, with: replacement, in: .english)
            XCTAssertFalse(allowed, typed)
        }
        await assertKept([("עמ׳", .hebrew), ("מס׳", .hebrew), ("«עמ׳»", .hebrew), ("«מס׳»", .hebrew)])
    }

    func testAListedAbbreviationWithASemicolonIsAWord() async {
        let router = makeRouter(knowing: [:])
        for (typed, replacement) in [("еджвк", "tl;dr"), ("ЕДЖВК", "TL;DR"), ("«еджвк»", "«tl;dr»")] {
            let allowed = await router.allowsReplacement(of: typed, with: replacement, in: .english)
            XCTAssertTrue(allowed, replacement)
        }
    }

    func testSwitchedOffTrigramModelsAreTreatedAsMissingOnes() async {
        await MainActor.run { SettingsManager.shared.setDecisionComponent(.trigramModel, enabled: false) }
        let router = makeRouter(knowing: [:])
        let term = await router.allowsReplacement(of: "вщсвшк", with: "docdir", in: .english)
        XCTAssertTrue(term)
        let fragments = await router.allowsReplacement(of: "виджета", with: "dbl;tnf", in: .english)
        XCTAssertFalse(fragments)
    }

    func testAListedCompoundIsAWordWhateverItsParts() async {
        let router = makeRouter(knowing: [:])
        let allowed = await router.allowsReplacement(of: "rjt-xnj", with: "кое-что", in: .russian)
        XCTAssertTrue(allowed)
    }

    func testHyphenAndApostropheCompoundsAreWords() async {
        let router = makeRouter()
        let hyphen = await router.allowsReplacement(of: "Tcnm-kb", with: "Есть-ли", in: .russian)
        XCTAssertTrue(hyphen)
        let apostrophe = await router.allowsReplacement(of: "вщтэе", with: "don't", in: .english)
        XCTAssertTrue(apostrophe)
    }

    func testEnglishWordsAreNotTurnedIntoNonWords() async throws {
        try skipWithoutTrigramModels()
        await assertKept([("recolor", .english), ("keybox", .english), ("mkdir", .english)])
    }

    func testRussianWordsAreNotTurnedIntoNonWords() async throws {
        try skipWithoutTrigramModels()
        await assertKept([("дамп", .russian), ("рефов", .russian), ("риджер", .russian)])
    }

    func testHebrewWordsAreNotTurnedIntoNonWords() async throws {
        try skipWithoutTrigramModels()
        await assertKept([("אוגוסט", .hebrew), ("אפריל", .hebrew), ("קוארטו", .hebrew)])
    }

    func testWrongLayoutWordsAreStillRepaired() async throws {
        try skipWithoutTrigramModels()
        await assertRepaired([
            ("ghbdtn", .english, "привет"),
            ("hfcrkflrf", .english, "раскладка"),
            ("руддщ", .russian, "hello"),
        ])
    }

    /// Words and terms no list may have are repaired when what was typed is implausible
    /// and the replacement is clearly less so.
    func testWrongLayoutWordsBeyondTheListsAreStillRepaired() async throws {
        try skipWithoutTrigramModels()
        await assertRepaired([
            ("נךאטמנשנרכמחיכהנ", .hebrew, "идентификаторами"),
            ("גאיתכלצטחבמנ", .hebrew, "вербальности"),
            ("עןאגןר", .hebrew, "gitdir"),
        ])
    }

    func testWrongLayoutTermInNoWordListIsStillAllowed() async throws {
        try skipWithoutTrigramModels("en", "ru")
        let allowed = await makeRouter().allowsReplacement(of: "вщсвшк", with: "docdir", in: .english)
        XCTAssertTrue(allowed)
    }

    /// The limit of the second condition: a term no list knows can still be changed when
    /// the replacement reads much better than it does.
    func testATermNoListKnowsCanStillBeChanged() async throws {
        try skipWithoutTrigramModels("en", "ru")
        let allowed = await makeRouter().allowsReplacement(of: "nukta", with: "тглеф", in: .russian)
        XCTAssertTrue(allowed)
    }

    // MARK: After a refusal

    /// "gitdir" is in no list, so "hello;gitdir" is refused. Converted whole, the same word
    /// becomes "helloÚgitdir", which nobody was offered before.
    func testARefusedSplitIsNotReplacedSomeOtherWay() async throws {
        try skipWithoutTrigramModels()
        let probe = DecisionProbe()
        let planned = await DecisionProbe.$current.withValue(probe) {
            await engine.planCorrection("יקךךם;עןאגןר", expectedLayout: .hebrew)
        }
        XCTAssertNil(planned.result.corrected)
        XCTAssertTrue(probe.events.contains { $0.step == .smartSplit && $0.note == .replacementNotAWord }, "\(probe.events)")
        XCTAssertFalse(probe.events.contains { $0.note == .noBetterSplit })
    }

    func testKnownWordsAroundASemicolonTypedAsItselfAreRepaired() async throws {
        try skipWithoutTrigramModels()
        await assertRepaired([("יקךךם;׳םרךג", .hebrew, "hello;world")])
    }

    /// The next word must not convert a short word that was kept.
    func testAKeptWordIsNotConvertedByTheWordAfterIt() async throws {
        try skipWithoutTrigramModels()
        await engine.rememberAsPending("yt", as: .heFromEnLayout)
        let planned = await engine.planCorrection("akuo", expectedLayout: .english)
        XCTAssertNil(planned.result.pendingCorrection)
        let converted = await engine.contextualCascadeCorrection(for: "yt", targetLanguage: .russian)
        XCTAssertNil(converted)
    }

    /// Two words in a row are refused, the second while the first waits for it.
    func testTwoRefusedWordsInARowChangeNeither() async throws {
        try skipWithoutTrigramModels()
        await MainActor.run { SettingsManager.shared.setDecisionComponent(.systemSpellChecker, enabled: false) }
        await engine.rememberAsPending("yt", as: .heFromEnLayout)
        let planned = await engine.planCorrection("дамп", expectedLayout: .russian)
        XCTAssertNil(planned.result.corrected)
        XCTAssertNil(planned.result.pendingCorrection)
        // What the event monitor asks before it changes the word before a replaced one.
        let converted = await engine.contextualCascadeCorrection(for: "yt", targetLanguage: .russian)
        XCTAssertNil(converted)
    }

    /// The hotkey takes back or cycles the last word, never the one before a refused word.
    func testARefusedWordLeavesNothingOfTheWordBeforeIt() async throws {
        try skipWithoutTrigramModels()
        let first = await engine.planCorrection("ghbdtn", expectedLayout: .english)
        XCTAssertEqual(first.result.corrected, "привет")
        _ = await engine.planCorrection("дамп", expectedLayout: .russian)
        let cycled = await engine.cycleCorrection()
        XCTAssertNil(cycled)
    }

    /// The sentence count has no effect on the next word that a test could rely on, so it is
    /// read directly. Smart splits and the verifier are off so that the refusal comes from the
    /// last check, behind the count.
    func testARefusedWordDoesNotSetTheLanguageOfTheSentence() async throws {
        try skipWithoutTrigramModels()
        let verifies = await MainActor.run { SettingsManager.shared.isVerifierEnabled }
        await MainActor.run {
            SettingsManager.shared.isVerifierEnabled = false
            SettingsManager.shared.setDecisionComponent(.smartSplit, enabled: false)
        }
        for _ in 0..<2 {
            let probe = DecisionProbe()
            let refused = await DecisionProbe.$current.withValue(probe) {
                await engine.planCorrection("recolor,keybox", expectedLayout: .english)
            }
            XCTAssertNil(refused.result.corrected)
            XCTAssertTrue(probe.events.contains { $0.step == .policy && $0.note == .replacementNotAWord }, "\(probe.events)")
        }
        await MainActor.run { SettingsManager.shared.isVerifierEnabled = verifies }
        let language = await engine.sentenceDominantLanguage
        XCTAssertNil(language)
    }

    // MARK: Suggestions

    private func assertSuggested(
        _ typed: String,
        layout: Language,
        replacement: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let planned = await engine.planCorrection(typed, expectedLayout: layout)
        guard case .hint = planned.plan else {
            return XCTFail("\(typed): no suggestion, \(planned.plan)", file: file, line: line)
        }
        let applied = await engine.applyPendingSuggestion()
        XCTAssertEqual(applied?.corrected, replacement, file: file, line: line)
    }

    /// Below the minimum length a word is left to the hotkey, which converts anything.
    func testSuggestionIsKeptForAWordThatWouldNotBeReplacedAutomatically() async throws {
        try skipWithoutTrigramModels()
        await MainActor.run { SettingsManager.shared.minAutoCorrectWordLength = 18 }
        await assertSuggested("עןאגןר", layout: .hebrew, replacement: "gitdir")
        await assertSuggested("дамп", layout: .russian, replacement: "ךכהע")
    }

    /// A held Enter applies a suggestion with nobody asking for it.
    func testHeldEnterDoesNotApplyASuggestionThatIsNotAWord() async throws {
        try skipWithoutTrigramModels()
        await MainActor.run { SettingsManager.shared.minAutoCorrectWordLength = 18 }
        _ = await engine.planCorrection("дамп", expectedLayout: .russian)
        let automatic = await engine.applyPendingSuggestion(askedByUser: false)
        XCTAssertNil(automatic)
        // The hotkey converts it as any other word that nothing was proposed for.
        let cycled = await engine.cycleCorrection()
        XCTAssertNil(cycled)
        let asked = await engine.correctLastWord("дамп")
        XCTAssertEqual(asked, "ךכהע")
    }

    /// The check of a suggestion gives way to other work, so another word can get one before
    /// it ends.
    func testHeldEnterKeepsASuggestionMadeDuringTheCheck() async {
        for isWord in [false, true] {
            let validator = WaitingValidator(confidence: isWord ? 1 : 0)
            let router = ConfidenceRouter(
                settings: SettingsManager.shared,
                loadNgramModel: { _ in NgramLanguageModel(logProbs: [:]) },
                wordValidator: validator
            )
            let engine = CorrectionEngine(settings: SettingsManager.shared, router: router)
            await engine.suggest("ךכהע", for: "дамп", as: .heFromRuLayout)
            async let held = engine.applyPendingSuggestion(askedByUser: false)
            await fulfillment(of: [validator.wasAsked], timeout: 10)
            await engine.suggest("привет", for: "ghbdtn", as: .ruFromEnLayout)
            validator.answer()
            let applied = await held
            XCTAssertEqual(applied?.corrected, isWord ? "ךכהע" : nil)
            let left = await (engine.pendingSuggestion?.corrected, engine.cyclingState?.originalText)
            XCTAssertEqual(left.0, "привет", "is a word: \(isWord)")
            XCTAssertEqual(left.1, "ghbdtn", "is a word: \(isWord)")
        }
    }

    /// Types "дамп" and presses Enter, which is held and then sent with the word unchanged,
    /// types `more`, then presses the hotkey. Returns what it did to the text field.
    @MainActor
    private func hotkeyAfterRefusedHeldEnter(typing more: [CGKeyCode]) async throws -> (deleted: Int, inserted: String)? {
        let settings = SettingsManager.shared
        let saved = (
            settings.holdEnterForCorrection, settings.autoSwitchLayout,
            settings.hotkeyEnabled, settings.manualTriggerMode
        )
        defer {
            (settings.holdEnterForCorrection, settings.autoSwitchLayout,
             settings.hotkeyEnabled, settings.manualTriggerMode) = saved
        }
        settings.holdEnterForCorrection = true
        settings.autoSwitchLayout = false  // keeps the machine's input source as it is
        settings.hotkeyEnabled = true
        settings.manualTriggerMode = .doubleTapShift
        settings.minAutoCorrectWordLength = 18
        _ = await engine.planCorrection("hello")  // loads what the Enter would wait for

        let time = MockTimeProvider()
        let encoder = MockCharacterEncoder()
        for (code, letter) in zip([12, 13, 14, 15] as [CGKeyCode], ["д", "а", "м", "п"]) {
            encoder.mapping[code] = letter
        }
        let monitor = EventMonitor(engine: engine, timeProvider: time, charEncoder: encoder)
        monitor.skipPIDCheck = true
        monitor.skipSecureInputCheck = true
        monitor.skipEventPosting = true
        let proxy = unsafeBitCast(Int(0), to: CGEventTapProxy.self)
        func send(_ type: CGEventType, _ code: CGKeyCode, flags: CGEventFlags? = nil) {
            let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: code, keyDown: true)!
            if let flags { event.flags = flags }
            _ = monitor.handleEvent(proxy: proxy, type: type, event: event)
            time.advance(by: 0.04)
        }

        for code: CGKeyCode in [12, 13, 14, 15, 36] { send(.keyDown, code) }
        try await settle { monitor.releasedEnterCount > 0 }
        XCTAssertNil(monitor.lastReplacement)
        XCTAssertEqual(monitor.releasedEnterCount, 1)
        for code in more { send(.keyDown, code) }
        for _ in 0..<2 {
            // Left Shift down and up, with the device bit real events carry.
            send(.flagsChanged, 56, flags: CGEventFlags(rawValue: CGEventFlags.maskShift.rawValue | 0x02))
            send(.flagsChanged, 56, flags: [])
        }
        try await settle { monitor.lastReplacement != nil }
        return monitor.lastReplacement.map { ($0.deletedCount, $0.insertedText) }
    }

    /// Waits until `isDone`, 10 s at the most, and then a little for what comes after it.
    @MainActor
    private func settle(until isDone: () -> Bool) async throws {
        for _ in 0..<100 where !isDone() { try await Task.sleep(nanoseconds: 100_000_000) }
        try await Task.sleep(nanoseconds: 800_000_000)
    }

    /// The first press converts the word and the space behind it stays, so the second one
    /// has to find the space there to take the conversion back.
    @MainActor
    func testSecondHotkeyPressTakesBackTheConversionOfARefusedWord() async throws {
        let settings = SettingsManager.shared
        let saved = (settings.autoSwitchLayout, settings.hotkeyEnabled, settings.manualTriggerMode)
        defer { (settings.autoSwitchLayout, settings.hotkeyEnabled, settings.manualTriggerMode) = saved }
        settings.autoSwitchLayout = false  // keeps the machine's input source as it is
        settings.hotkeyEnabled = true
        settings.manualTriggerMode = .doubleTapShift
        settings.minAutoCorrectWordLength = 3
        _ = await engine.planCorrection("hello")

        let time = MockTimeProvider()
        let encoder = MockCharacterEncoder()
        let codes: [CGKeyCode] = [12, 13, 14, 15, 16, 17, 18]
        for (code, letter) in zip(codes, "виджета") { encoder.mapping[code] = String(letter) }
        let monitor = EventMonitor(engine: engine, timeProvider: time, charEncoder: encoder)
        monitor.skipPIDCheck = true
        monitor.skipSecureInputCheck = true
        monitor.skipEventPosting = true
        let proxy = unsafeBitCast(Int(0), to: CGEventTapProxy.self)
        func send(_ type: CGEventType, _ code: CGKeyCode, flags: CGEventFlags? = nil) {
            let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: code, keyDown: true)!
            if let flags { event.flags = flags }
            _ = monitor.handleEvent(proxy: proxy, type: type, event: event)
            time.advance(by: 0.04)
        }
        func pressHotkey(for text: String) async throws {
            for _ in 0..<2 {
                send(.flagsChanged, 56, flags: CGEventFlags(rawValue: CGEventFlags.maskShift.rawValue | 0x02))
                send(.flagsChanged, 56, flags: [])
            }
            try await settle { monitor.lastReplacement?.insertedText == text }
        }

        for code in codes + [49] { send(.keyDown, code) }
        try await Task.sleep(nanoseconds: 800_000_000)
        XCTAssertNil(monitor.lastReplacement)
        try await pressHotkey(for: "dbl;tnf ")
        XCTAssertEqual(monitor.lastReplacement?.insertedText, "dbl;tnf ")
        try await pressHotkey(for: "виджета ")
        XCTAssertEqual(monitor.lastReplacement?.insertedText, "виджета ")
        XCTAssertEqual(monitor.lastReplacement?.deletedCount, "dbl;tnf ".count)
    }

    /// The test monitor posts no events, so this and the next test show which word the
    /// hotkey takes, not that an app still has it in its field after the Enter.
    @MainActor
    func testHotkeyAfterARefusedHeldEnterTakesThatWord() async throws {
        try skipWithoutTrigramModels()
        let done = try await hotkeyAfterRefusedHeldEnter(typing: [])
        // With the Enter behind the word, which the session keeps as \r.
        XCTAssertEqual(done?.inserted, "ךכהע\r")
        XCTAssertEqual(done?.deleted, "дамп\r".count)
    }

    /// The hotkey used to apply what was refused for the word before.
    @MainActor
    func testHotkeyAfterARefusedHeldEnterConvertsTheNextWord() async throws {
        try skipWithoutTrigramModels()
        let done = try await hotkeyAfterRefusedHeldEnter(typing: [5, 4, 11, 2, 17, 45])  // "ghbdtn"
        XCTAssertEqual(done?.inserted, "привет")
    }

    func testHeldEnterKeepsRepairingWordsJoinedBySentenceMarks() async throws {
        try skipWithoutTrigramModels()
        await MainActor.run { SettingsManager.shared.minAutoCorrectWordLength = 18 }
        _ = await engine.planCorrection("ghbdtn!rfr", expectedLayout: .english)
        let automatic = await engine.applyPendingSuggestion(askedByUser: false)
        XCTAssertEqual(automatic?.corrected, "привет!как")
    }

    func testHeldEnterKeepsRepairingWordsJoinedByAnEllipsis() async throws {
        try skipWithoutTrigramModels()
        await MainActor.run { SettingsManager.shared.minAutoCorrectWordLength = 18 }
        _ = await engine.planCorrection("ghbdtn…rfr", expectedLayout: .english)
        let automatic = await engine.applyPendingSuggestion(askedByUser: false)
        XCTAssertEqual(automatic?.corrected, "привет…как")
    }

    func testHeldEnterRefusalIsShownOnTheAlgorithmPage() async throws {
        try skipWithoutTrigramModels()
        await MainActor.run { SettingsManager.shared.minAutoCorrectWordLength = 18 }
        let words = await DecisionPlayground.check(
            "дамп",
            engine: engine,
            knowledge: KnowledgeLookup(),
            app: .readsText,
            endsWithEnter: true,
            settings: PlaygroundApplySettings()
        )
        let events = try XCTUnwrap(words.first).events
        XCTAssertTrue(events.contains {
            $0.step == .holdEnter && $0.note == .replacementNotAWord && $0.arguments == ["ךכהע"]
        }, "\(events)")
        XCTAssertFalse(events.contains { $0.note == .nothingBeforeSending })
    }

    // MARK: The previous word

    func testRefusedWordDoesNotDropThePreviousWordsCorrection() async throws {
        try skipWithoutTrigramModels()
        await engine.rememberAsPending("ghbdtn", as: .ruFromEnLayout)
        let planned = await engine.planCorrection("recolor", expectedLayout: .english)
        XCTAssertNil(planned.result.corrected)
        XCTAssertEqual(planned.result.pendingOriginal, "ghbdtn")
        XCTAssertEqual(planned.result.pendingCorrection, "привет")
        // The layout switches to the target language, and the kept word gives none.
        XCTAssertNil(planned.result.targetLanguage)
    }

    func testPreviousWordIsRepairedBeforeAWordNoListHas() async throws {
        try skipWithoutTrigramModels()
        await engine.rememberAsPending("ghbdtn", as: .ruFromEnLayout)
        let planned = await engine.planCorrection("נךאטמנשנרכמחיכהנ", expectedLayout: .hebrew)
        XCTAssertEqual(planned.result.corrected, "идентификаторами")
        XCTAssertEqual(planned.result.pendingCorrection, "привет")
    }

    func testPreviousWordNoListHasIsRepaired() async throws {
        try skipWithoutTrigramModels()
        await engine.rememberAsPending("גאיתכלצטחבמנ", as: .ruFromHeLayout)
        let planned = await engine.planCorrection("ghbdtn", expectedLayout: .english)
        XCTAssertEqual(planned.result.pendingCorrection, "вербальности")
    }

    func testRefusedPreviousWordIsShownOnTheAlgorithmPage() async throws {
        try skipWithoutTrigramModels()
        await engine.rememberAsPending("дамп", as: .heFromRuLayout)
        let probe = DecisionProbe()
        let planned = await DecisionProbe.$current.withValue(probe) {
            await engine.planCorrection("akuo", expectedLayout: .english)
        }
        XCTAssertEqual(planned.result.corrected, "שלום")
        XCTAssertNil(planned.result.pendingCorrection)
        XCTAssertTrue(probe.events.contains {
            $0.step == .deferredWords && $0.note == .replacementNotAWord && $0.arguments == ["ךכהע"]
        }, "\(probe.events.filter { $0.step == .deferredWords })")
    }

    // MARK: The user's dictionary

    private func addRule(_ token: String, prefer hypothesis: LanguageHypothesis) async {
        await UserDictionary.shared.addRule(UserDictionaryRule(
            token: token, action: .preferHypothesis(hypothesis.rawValue), source: .manual
        ))
    }

    func testDictionaryRuleAllowsTheConversionItAsksFor() async {
        await addRule("дамп", prefer: .heFromRuLayout)
        let allowed = await makeRouter().allowsReplacement(of: "дамп", with: "ךכהע", in: .hebrew)
        XCTAssertTrue(allowed)
    }

    /// The rule has to name the language typed in as well as the one meant.
    func testDictionaryRuleForAnotherSourceLanguageAllowsNothing() async {
        let router = makeRouter(knowing: [:])
        await addRule("виджета", prefer: .enFromHeLayout)
        let other = await router.allowsReplacement(of: "виджета", with: "dbl;tnf", in: .english)
        XCTAssertFalse(other)
        await addRule("виджета", prefer: .enFromRuLayout)
        let asked = await router.allowsReplacement(of: "виджета", with: "dbl;tnf", in: .english)
        XCTAssertTrue(asked)
    }

    func testDictionaryRuleForAnotherLanguageAllowsNothing() async throws {
        try skipWithoutTrigramModels("ru", "he")
        await addRule("дамп", prefer: .enFromRuLayout)
        let allowed = await makeRouter().allowsReplacement(of: "дамп", with: "ךכהע", in: .hebrew)
        XCTAssertFalse(allowed)
    }

    func testSwitchedOffDictionaryAllowsNothing() async throws {
        try skipWithoutTrigramModels("ru", "he")
        await addRule("дамп", prefer: .heFromRuLayout)
        await MainActor.run { SettingsManager.shared.setDecisionComponent(.userDictionary, enabled: false) }
        let allowed = await makeRouter().allowsReplacement(of: "дамп", with: "ךכהע", in: .hebrew)
        XCTAssertFalse(allowed)
    }
}

/// Finds every word as likely, after `answer()` if it waits.
private final class WaitingValidator: WordValidator, @unchecked Sendable {
    let wasAsked = XCTestExpectation(description: "asked about a word")
    private let mayAnswer: DispatchSemaphore
    private let confidence: Double

    init(confidence: Double, isWaiting: Bool = true) {
        self.confidence = confidence
        mayAnswer = DispatchSemaphore(value: isWaiting ? 0 : 1)
        wasAsked.assertForOverFulfill = false
    }

    func answer() { mayAnswer.signal() }

    func confidence(for text: String, language: Language) -> Double {
        wasAsked.fulfill()
        if mayAnswer.wait(timeout: .now() + 10) == .success { mayAnswer.signal() }
        return confidence
    }
}

private extension CorrectionEngine {
    func suggest(_ corrected: String, for original: String, as hypothesis: LanguageHypothesis) {
        pendingSuggestion = PendingSuggestion(
            original: original, corrected: corrected,
            from: hypothesis.sourceLanguage ?? .english, to: hypothesis.targetLanguage,
            hypothesis: hypothesis, decisionLayoutHypothesis: hypothesis,
            features: nil, timestamp: Date(), bundleId: "test", transaction: nil
        )
        cyclingState = CyclingContext(
            originalText: original, alternatives: [], currentIndex: 0, wasAutomatic: true,
            autoHypothesis: hypothesis, timestamp: Date(), trailingSeparator: "", visibleAlternativesCount: 0
        )
    }

    /// Puts `text` where a word of too low confidence waits for the next one.
    func rememberAsPending(_ text: String, as hypothesis: LanguageHypothesis) {
        pendingWord = PendingWord(
            text: text,
            decision: LanguageDecision(
                language: hypothesis.targetLanguage, layoutHypothesis: hypothesis, confidence: 0.6, scores: [:]
            ),
            adjustedConfidence: 0.6,
            timestamp: Date(),
            isFirstWord: true,
            candidates: nil,
            isAmbiguousValid: false
        )
    }
}
