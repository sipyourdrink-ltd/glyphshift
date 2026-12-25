# How a word is decided

This page shows where each stage of automatic correction is in the code. What each step does is described in the
app: Settings → Algorithm, one block per step. The names below are the names on that page.
Only "Check of the new word" has no block there: the test field says when it kept a word as typed.

Paths to code are relative to `RightLayout/Sources/` unless they start with `RightLayout/` or `./`.

## From a key press to a corrected word

| Stage | Code | Result |
| --- | --- | --- |
| End of a word | `processCommittedBoundary` in `Engine/EventMonitor.swift` | a finished word to check |
| Before routing | `correctTextUnrestricted` in `Engine/CorrectionEngine+Decide.swift` | international terms, abbreviations, emoticons, one-letter Russian words, code and links are settled here |
| Router: firm rules | `routeUnrestricted` in `Core/ConfidenceRouter.swift` | the first rule that applies decides |
| Router: weighing the layouts | the same function, from `STEP 0` on | a layout, a language and a confidence |
| Router: last checks | `decisionEvidence` in `Core/ConfidenceRouter.swift` | the same, plus the margin over the runner-up and the kind of word |
| Correction policy | `evaluate` in `Engine/CorrectionDecisionPolicy.swift` | replace, suggest, hotkey only, or leave as typed |
| After routing | `correctTextUnrestricted` again, after the policy | the text to put in |
| Check of the new word | `allowsReplacement` in `Core/ConfidenceRouter+ReplacementGuard.swift` | the word stays as typed if the result fails the check below |
| Replacing the word | `replace` in `Services/SelectionReplacementService.swift` | the changed text in the app |

The stages look words up in four sources:

| Source | Code |
| --- | --- |
| Built-in lexicon, macOS spell checker | `Core/WordValidator.swift` |
| Frequency dictionaries | `Core/WordFrequencyModel.swift` |
| Letter trigrams | `Core/NgramLanguageModel.swift` |

A build without the [language model files](../README.md#language-models) has only the built-in lexicon and the macOS
spell checker, and no Core ML classifier. The same word can then be decided differently.

The hotkey takes another way, which starts at `handleHotkeyPress` in `Engine/EventMonitor.swift`.

## Two ways after the policy

The policy looks at the kind of word, the confidence, the margin, whether the app lets its text be read, and the
user's settings. Learning can then only make its answer more careful. What happens next depends on the kind of
word (`usesFastLane` in `correctTextUnrestricted`):

- **Short way.** Words of four letters or more without punctuation, and whitelisted short words. Words of any length
  with punctuation only at the edges, if it is still punctuation after the conversion, as in `Вщту!` → `Done!`. Known
  words typed with punctuation keys, and known words joined by a hyphen, as in `Tcnm-kb` → `Есть-ли`. Splitting and
  the verifier are skipped.
- **Long way.** Other short words and other words with punctuation, and only if the policy said "replace". They go
  through splitting at punctuation, short Hebrew words and the confidence threshold. The verifier checks the split
  result, and a whole word of more than three letters.

If the policy did not say "replace", every word takes the short way.

## The new word has to be a word

An automatic replacement must not turn a word into something that is not a word. `allowsReplacement` decides in this
order:

1. A conversion that a user dictionary rule asks for is allowed.
2. A result is refused if a changed word in it is not wholly in one of the English, Russian or Hebrew alphabets, or if
   a geresh, a gershayim or `"` stands between two letters that are not Hebrew.
3. A known word is allowed. So are known words with separators between them, if the separators were typed as separators
   and there are no digits. A word that the conversion did not change needs no list. Two kinds of English
   abbreviations are allowed too, although they are single letters with dots:
   - a fixed list, in small letters or capitals: "e.g.", "i.e.", "a.m.", "p.m.", "U.S.", "P.S.", "P.P.S.", "N.B.",
     "a.k.a." and "R.I.P.";
   - capitals with dots between them, such as "U.K." or "J.R.R.", if every dot came from a key that typed a letter other
     than a capital, as in `ГюЛю`. Two capitals need the last dot as well.
4. A result that does not look like a word is refused. Between its first and last letter only letters, hyphens,
   apostrophes, Hebrew marks, `"`, full stops and commas may stand, so `dbl;tnf` fails. A result made of single letters
   with marks around or between them, such as `u,`, is refused too, although the word lists contain single letters.
   "I'm", "I'd" and Hebrew abbreviations are exceptions.
5. For the rest, the letter trigrams compare the two. The replacement is allowed if the typed text is not a known word
   and reads clearly worse in its language than the replacement does in the other (`implausibleSourceNormGain` in
   `Resources/thresholds.json`). Without the trigram files, or with the "Letter trigrams" block switched off, it is
   allowed.

On the short way the check comes right after the policy. On the long way it comes when the new text is known, after
splitting or at the end. "Deferred words" and a suggestion applied by a held Enter are checked too.

Not checked:

- emoticons, Russian abbreviations and one-letter Russian words: they come from fixed lists before the router;
- "Previous short word": it has its own word test and leaves a refused word alone;
- the hotkey: there the user has asked for the conversion.

## Deferred words need a threshold set by hand

The "Deferred words" block does not change a word with the thresholds of the three correction styles. A word is
remembered on the long way when its confidence is below the standard path threshold but at least "Remember from"
(0.40 unless changed). In the Balanced+ and Aggressive styles the policy has already asked for more than that. In the
Safe style a word can be remembered, but the next word would need a confidence above 100% to confirm it. The step
works when "Standard path confidence" is set by hand: at 0.90, with the language model files, `.prtqc ghbdtn` becomes
`юзкейс привет`.

This does not help every word:

- A word typed with up to three letters is compared with the "Short word threshold" (0.58 unless changed) when that is
  the lower of the two. Keys that give a common short Hebrew word are the exception: while the "Short Hebrew words"
  block is on, such a word skips the threshold and is never remembered.
- A word typed with fewer than two letters is not corrected by this step.
- The next word has to be finished within 5 seconds ("Wait for the next word"), take the short way, go to the same
  language with a confidence above the standard path threshold, and pass the policy for an automatic replacement
  (`resolvePendingCascade`).
- The remembered word needs a confidence that is above the threshold once 0.20 is added.
- In an app that does not let its text be read, the remembered word is dropped.

"Previous short word" is a separate step and works: see `contextualCascadeCorrection`.

## See why a word was decided

- Type it into the test field of Settings → Algorithm. It lists what each block did with the word.
- In a test, use `DecisionPlayground.check`, as `RightLayout/Tests/DecisionPlaygroundTests.swift` does.
- `./scripts/debug_run.sh` writes the router's path for each word to the debug log.
  [SECURITY.md](../SECURITY.md) says what the log contains.

## Where the numbers are

- `Core/DecisionPipeline.swift`: most of the values the Algorithm page can change, with their defaults
- `Settings/SettingsManager.swift`: the rest of them, which are the fast path and standard path confidence, the
  minimum word length and the two limits for apps that do not let their text be read. The default length and the
  default confidence for such apps are in `AutoCorrectionLimits` in `Engine/CorrectionDecisionPolicy.swift`
- `Resources/thresholds.json`: other thresholds of the router and the engine; some are still literal numbers in the
  code
- `forPreset` in `Engine/CorrectionDecisionPolicy.swift`: how the Safe and the Aggressive style shift the policy
- `BehaviorPreset` in `Settings/SettingsManager.swift`: the fast path and standard path thresholds of each style

When you change a step, follow [Changing How Words Are Decided](../CONTRIBUTING.md#changing-how-words-are-decided).

[word-check-algorithm.ru.md](word-check-algorithm.ru.md) goes into more detail, in Russian. It describes the fork this
code took changes from, so its line numbers, and some of what it says, do not match this repository.
