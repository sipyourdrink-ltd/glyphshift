import Foundation

/// The last condition on an automatic replacement: it must not turn what was typed into
/// something that is not a word.
extension ConfidenceRouter {
    /// Marks that hold one word together: "Есть-ли", "don't", Hebrew geresh and gershayim.
    private static let compoundMarks: Set<Character> = ["-", "'", "’", "׳", "״", "\""]
    /// Also the marks that join two words: "привет.как".
    private static let joiningMarks = compoundMarks.union([".", ","])
    /// Marks that stand between two words typed without a space: "привет!как".
    private static let sentenceMarks: Set<Character> = [".", ",", "!", "?", ":"]
    /// Endings behind a mark that no bundled list has as words: "it'll", "I'd", "ну-ка".
    private static let boundEndings: [Language: [String]] = [.english: ["'d", "'ll", "'ve"], .russian: ["-ка"]]
    /// Abbreviations of single letters with dots, from the first letter to the last, in small
    /// letters or capitals. No list has them.
    private static let dottedAbbreviations: Set<String> = [
        "e.g", "i.e", "a.m", "p.m", "u.s", "p.s", "p.p.s", "n.b", "a.k.a", "r.i.p",
    ]

    /// Whether `typed` may be replaced with `replacement` without being asked.
    ///
    /// A conversion that a user dictionary rule asks for always may. Otherwise one with a
    /// Hebrew mark between letters that are not Hebrew never may, and neither may one with a
    /// changed word that is not in the alphabet of one language, and for the rest:
    /// either the replacement is a word of `target` (or known words with separators that
    /// were typed between them), or it looks like a word and what was typed is no word of its own
    /// language and reads clearly less like it than the replacement reads like `target`.
    /// The second half keeps names, terms and word forms that no list has ("docdir"). It
    /// compares two trigram models; without either of them there is nothing to compare, and
    /// the look alone decides.
    func allowsReplacement(of typed: String, with replacement: String, in target: Language) async -> Bool {
        let source = dominantScriptLanguage(typed)
        // A conversion the user asked for in their dictionary needs no other evidence. It
        // has to be this conversion: the same language typed in and the same one meant.
        if let source, DecisionPipeline.isEnabled(.userDictionary),
           case .preferHypothesis(let name)? = await UserDictionary.shared.lookup(typed)?.action,
           let asked = LanguageHypothesis(rawValue: name),
           asked.sourceLanguage == source, asked.targetLanguage == target {
            return true
        }

        // Its pieces can be listed words ("be״m"), so this comes before the lists.
        if hasHebrewMarkBetweenForeignLetters(replacement)
            || hasWordOutsideOneAlphabet(replacement, typedAs: typed) { return false }
        if isKnownReplacement(replacement, language: target)
            || areKnownWords(replacement, typedAs: typed, language: target)
            || (target == .english && areDottedCapitals(replacement, typedAs: typed)) { return true }

        // Whatever the models make of its letters, "שי,/הד" is not a word, and neither is "u,".
        guard isWordShaped(replacement, marks: Self.joiningMarks),
              !isSingleLetters(replacement, language: target, besideSeparator: false) else { return false }

        // Switched off, the models are as good as missing.
        if !DecisionPipeline.isEnabled(.trigramModel)
            || !hasNgramModel(target) || source.map(hasNgramModel) == false { return true }
        guard let source, !isListedEntry(typed, language: source),
              wordValidator.confidence(for: typed, language: source) < 1.0 else {
            return false
        }
        let typedScore = scoreWithNgramNormalized(typed, language: source)
        let replacementScore = scoreWithNgramNormalized(replacement, language: target)
        return replacementScore - typedScore >= thresholds.implausibleSourceNormGain
    }

    /// Whether a geresh, gershayim or `"` stands between two letters that are not Hebrew.
    /// A Hebrew abbreviation read in another layout looks like that ("בע״מ" → "be״m"). Text
    /// such as say"hello looks the same and is refused with it.
    private func hasHebrewMarkBetweenForeignLetters(_ text: String) -> Bool {
        let characters = Array(text)
        func isForeignLetter(_ character: Character) -> Bool {
            character.isLetter && dominantScriptLanguage(String(character)) != .hebrew
        }
        return characters.indices.dropFirst().dropLast().contains { i in
            ["׳", "״", "\""].contains(characters[i])
                && isForeignLetter(characters[i - 1]) && isForeignLetter(characters[i + 1])
        }
    }

    /// Whether letters that stand together in `text`, some of them changed, are not all in the
    /// alphabet of one language. A character that the layouts do not have stays as typed
    /// ("ghbdtn\u{301}" → "привеn\u{301}"), and some keys give letters of other languages
    /// ("יקךךם;׳םרךג" → "helloÚworld").
    private func hasWordOutsideOneAlphabet(_ text: String, typedAs typed: String) -> Bool {
        // With another length, nothing says which characters are the same ones.
        let before = typed.count == text.count ? Array(typed) : []
        var alphabets: Set<Language?> = []
        var isChanged = false
        for (i, character) in text.enumerated() {
            if character.isLetter {
                alphabets.insert(alphabet(of: character))
                if before.isEmpty || before[i] != character { isChanged = true }
            } else {
                if isChanged, alphabets.count > 1 || alphabets.contains(nil) { return true }
                alphabets = []
                isChanged = false
            }
        }
        return isChanged && (alphabets.count > 1 || alphabets.contains(nil))
    }

    private func alphabet(of letter: Character) -> Language? {
        let scalars = String(letter).precomposedStringWithCanonicalMapping.unicodeScalars
        guard scalars.count == 1, let scalar = scalars.first else { return nil }
        switch scalar {
        case "a"..."z", "A"..."Z": return .english
        case "а"..."я", "А"..."Я", "ё", "Ё": return .russian
        case "א"..."ת": return .hebrew
        default: return nil
        }
    }

    /// Whether `text`, punctuation around it aside, is a word of `language` or a compound
    /// of its words.
    private func isKnownReplacement(_ text: String, language: Language, besideSeparator: Bool = false) -> Bool {
        if language == .russian, knownRussianPrepositions.contains(text.lowercased()) { return true }

        // An entry listed as a whole, with its mark, does not depend on its parts.
        if isListedEntry(text, language: language) { return true }
        if language == .english, let first = text.firstIndex(where: \.isLetter),
           let last = text.lastIndex(where: \.isLetter),
           Self.dottedAbbreviations.contains(text[first...last].lowercased()) { return true }

        return isWordShaped(text, marks: Self.compoundMarks)
            && !isSingleLetters(text, language: language, besideSeparator: besideSeparator)
            && wordValidator.confidence(for: withoutBoundEnding(text, language: language), language: language) >= 1.0
    }

    /// Whether `text`, punctuation around it aside, is capitals with dots between them: "P.S.",
    /// "U.K.", "J.R.R.". The dots have to come from a small letter, as from the "ю" of "ЗюЫю":
    /// typed as dots, they can stand in Russian initials, and a capital "Ю" in "ЛЮЛЮ". Two
    /// capitals need the last dot as well: "N.P" is how "ТюЗ" reads.
    private func areDottedCapitals(_ text: String, typedAs typed: String) -> Bool {
        let pairs = Array(zip(typed, text))
        guard typed.count == text.count,
              let first = pairs.firstIndex(where: { $0.1.isLetter }),
              let last = pairs.lastIndex(where: { $0.1.isLetter }), last > first else { return false }
        // Hebrew letters are neither small nor capital.
        func isDot(_ pair: (Character, Character)) -> Bool {
            pair.1 == "." && pair.0.isLetter && !pair.0.isUppercase
        }
        let alternate = pairs[first...last].enumerated().allSatisfy { offset, pair in
            offset.isMultiple(of: 2) ? pair.1.isUppercase : isDot(pair)
        }
        let endsWithDot = last + 1 < pairs.count && isDot(pairs[last + 1])
        return alternate && (endsWithDot || last - first > 2)
    }

    /// The word before one of the `boundEndings` of `text`, or `text` when it has none. The
    /// only single letter that counts as such a word is "I": the lists have the others too.
    private func withoutBoundEnding(_ text: String, language: Language) -> String {
        guard let last = text.lastIndex(where: \.isLetter) else { return text }
        let core = text[...last].lowercased().replacingOccurrences(of: "’", with: "'")
        for ending in Self.boundEndings[language] ?? [] where core.hasSuffix(ending) {
            let word = core.dropLast(ending.count)
            let letters = word.filter(\.isLetter)
            if letters.count > 1 || letters == "i" { return String(word) }
        }
        return text
    }

    /// Whether `text` is single letters with marks around or between them: "n'u", "u,". The
    /// lists have single letters too, so these would pass as words. Some are words: "I'm",
    /// "I'd", and in Hebrew one letter with a geresh behind it ("ג׳") or two with gershayim
    /// between them ("ד״ר").
    ///
    /// `besideSeparator`: `text` is a part of a longer one, so a mark stands next to it even
    /// if it has none itself. There a one-letter word also counts: "I,", "а!как".
    private func isSingleLetters(_ text: String, language: Language, besideSeparator: Bool) -> Bool {
        let runs = text.split(whereSeparator: { !$0.isLetter })
        guard besideSeparator || runs.joined().count < text.count,
              runs.allSatisfy({ $0.count == 1 }) else { return false }
        if besideSeparator,
           CorrectionEngine.singleLetterWords[language]?.contains(text.lowercased()) == true {
            return false
        }
        if language == .hebrew {
            guard text.first?.isLetter == true, runs.count <= 2 else { return true }
            if runs.count == 1 {
                return !["׳", "'", "’"].contains(text.dropFirst().first)
            }
            return !["״", "\""].contains(text[runs[0].endIndex..<runs[1].startIndex])
        }
        return !["i'm", "i'd"].contains(runs.joined(separator: "'").lowercased())
    }

    /// Whether a bundled list has `text`, with or without the marks around it, as one entry
    /// with more than letters in it: "עמ׳", "кое-что", "tl;dr". The validators ask about
    /// runs of letters only.
    private func isListedEntry(_ text: String, language: Language) -> Bool {
        var text = text
        if language == .hebrew {
            // The lists have geresh and gershayim; the PC layout types ' and " for them.
            text = text.replacingOccurrences(of: "'", with: "׳").replacingOccurrences(of: "\"", with: "״")
        }
        guard let first = text.firstIndex(where: \.isLetter),
              let last = text.lastIndex(where: \.isLetter) else { return false }
        // The mark next to a letter can belong to the entry; in "«עמ׳»" the outer ones do not.
        let before = first == text.startIndex ? first : text.index(before: first)
        let after = text.index(after: last) == text.endIndex ? last : text.index(after: last)
        return [text[...], text[first...last], text[before...last], text[first...after], text[before...after]]
            .map(String.init)
            .contains { entry in
                entry.contains { !$0.isLetter }
                    && (BuiltinLexicon.contains(entry, language: language)
                        || WordFrequencyModel.shared(language.rawValue)?.contains(entry) == true)
            }
    }

    /// Whether `text` is known words with separators between them that were typed as
    /// separators: the same character in both, or a sentence mark from a key that typed no
    /// letter. A mark that took a letter's place ("щрбс" → "oh,c", "dbl;tnf") cuts a word to
    /// pieces. Each word is looked up in the language of its letters, as in "привет-שלום",
    /// and one that stays as typed needs no list. Digits are refused whatever the lists say.
    private func areKnownWords(_ text: String, typedAs typed: String, language: Language) -> Bool {
        guard typed.count == text.count, !text.contains(where: \.isNumber) else { return false }
        var words = [(text: "", isChanged: false)]
        var script: Language?  // of the last letter of the word
        var isJoined = true    // no mark that was typed as itself stands behind that letter
        for (was, now) in zip(typed, text) {
            if now.isLetter {
                let next = dominantScriptLanguage(String(now))
                if let script, let next, script != next {
                    if isJoined { return false }
                    // The mark between the two words is part of neither: "I" in "I-שלום".
                    words[words.count - 1].text.removeLast()
                    words.append(("", false))
                }
                script = next ?? script
                isJoined = true
            } else if Self.compoundMarks.contains(now) {
                isJoined = was != now
            } else {
                guard was == now || (Self.sentenceMarks.contains(now) && !was.isLetter) else { return false }
                words.append(("", false))
                script = nil
                continue
            }
            words[words.count - 1].text.append(now)
            if was != now { words[words.count - 1].isChanged = true }
        }
        words.removeAll { !$0.text.contains(where: \.isLetter) }
        // A separator stands next to each word unless the text is one word without any.
        let hasSeparator = words.first.map { $0.text.count < text.count } ?? false
        return !words.isEmpty && words.allSatisfy { word in
            !word.isChanged || isKnownReplacement(
                word.text,
                language: dominantScriptLanguage(word.text) ?? language,
                besideSeparator: hasSeparator
            )
        }
    }

    /// The lists are asked about the runs of letters, so anything else in the middle
    /// ("dbl;tnf", "the42and") would leave pieces that pass without being a word together.
    /// Digits and marks before the first letter and behind the last one do not matter ("node16").
    private func isWordShaped(_ text: String, marks: Set<Character>) -> Bool {
        let core = text.drop(while: { !$0.isLetter }).reversed().drop(while: { !$0.isLetter })
        return !core.isEmpty
            && core.allSatisfy { $0.isLetter || marks.contains($0) }
    }
}
