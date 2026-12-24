# Adding a language

GlyphShift corrects Russian, English and Hebrew. These three are written into the code, so the
first new language needs step 1 below. After that a language is mostly data.

This page is about languages people type in. Translating the app's interface is separate.

## What a language needs

GlyphShift helps when a language has its own keyboard layout, each key types a letter, and people
switch between that layout and a Latin one. Some things make it more work:

| If the language | Then |
| --- | --- |
| shares an alphabet with a supported one | the app has to tell the two apart, and must leave correct words of both alone |
| has no spelling dictionary in macOS | it needs a word list with a licence that allows sharing it |
| types some letters with a dead key, or two letters with one key | the layout table needs those cases |
| joins letters into syllables, or adds vowel signs to them | the app first needs a step that composes and splits them |
| is typed through an input method that turns Latin letters into characters | it does not fit: there is no second layout to mix up |

A new language is added when someone who types in it every day opens a pull request and can check
the result.

## Languages to start with

All four have a layout of their own that people mix up with the Latin one.

| Language | In its favour | What it needs |
| --- | --- | --- |
| Arabic | probably the most Mac users of the four; macOS has a spelling dictionary | the PC layout types two letters with one key (`لا`); vowel marks are optional and have to be ignored |
| Korean | macOS has a spelling dictionary; words are separated by spaces | it is typed through a system input method that joins letters into syllables, so the app has to compose and split them |
| Thai | each key types one character | macOS has no spelling dictionary, and words are written without spaces, so the app has to find where a word ends |
| Greek | the smallest change: one alphabet, one layout, and macOS has a spelling dictionary | accents are typed with a dead key; fewer users |

Chinese, Japanese and Hindi are mostly typed in Latin letters that an input method turns into characters.
There is no second layout to mix up. What matters there is that the app leaves the input method alone.

## Step 1: describe languages as data

Adding a fourth case to `Language` shows what is fixed in the code:

- 18 `switch` statements in 8 files stop compiling. The compiler lists them.
- `alphabet(of:)` in `Core/ConfidenceRouter+ReplacementGuard.swift` still compiles and knows only Latin,
  Russian and Hebrew letters. Without the new letters, only a rule in the user dictionary corrects a word
  into the new language.
- 11 checks in 9 files still compile and take every Cyrillic letter for Russian. Find them with
  `grep -rnE "0x04[01]0|u\{0400\}" RightLayout/Sources`.
- Layouts are matched to languages in several places: two score tables, `macOSToLayoutID` and
  `enabledKeyboardLanguages` in `Core/InputSourceManager.swift`, and `mapLayoutToLanguage` in
  `Engine/EventMonitor.swift`.

Replace them with one description per language: its code, alphabet, layouts with their order of
preference, spelling dictionary codes, word lists and display name. Three things to keep:

- `LanguageHypothesis` names every pair of languages. Make it a source and a target, and keep the
  text form (`ru`, `ru_from_en`): the Core ML labels use it.
- The Core ML classifier knows only the nine current combinations. Skip it for other languages.
- Some rules exist only for Russian, such as one-letter prepositions and punctuation at the end of
  a word. Leave them Russian; a new language works without them.

This step must not change any correction: the existing tests pass unchanged.

## Step 2: add the language

1. **Layouts.** Add the Apple layout IDs to `targetLayouts` in `scripts/generate_layouts.swift` and run
   `python3 scripts/add_layouts.py`. It adds the new layouts to `Resources/layouts.json` and leaves
   the others alone. Do not regenerate the whole file: some keys come out differently in another
   version of macOS, and some were corrected by hand.
2. **Alphabet.** List the letters, not a Unicode range, and any mark that can stand inside a word,
   such as an apostrophe.
3. **Spelling dictionary.** Add the macOS dictionary code and two strings no dictionary should accept
   (`gibberishProbes` in `Core/WordValidator.swift`).
4. **Words.** Add common short words and slang to `Resources/language_data.json`. Say in the pull
   request where each list comes from and under which licence. Do not copy lists without a licence.
5. **Settings.** Add the language name to all three `Localizable.strings`.

Word lists with counts and trigram tables are optional: the app works without them, but recognizes fewer
words. [Training the language models](training-models.md) says how to make them from Wikipedia, and how to
train the classifier on your own computer or on a rented GPU.

## Step 3: check it

Add a test file for the language. It should show that:

- every letter key converts to the other layout and back, for each layout added;
- 100 common words typed in the wrong layout are corrected, short ones included;
- the same 100 words typed correctly stay as they are;
- 100 common English words stay as they are when the new language is on;
- nothing changes for people who have not turned the new language on.

For a language that shares an alphabet with another one, also turn both on and check that correct
words of each stay as they are. This is the hardest part.

Report the numbers in the pull request, including the words that fail. Then type in the language for
a day, or ask someone who writes it every day to do so.
