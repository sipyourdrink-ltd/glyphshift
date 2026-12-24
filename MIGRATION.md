# Source provenance

| Source | Commit |
| --- | --- |
| Earlier GlyphShift source | not published |
| [SergeyZh/RightLayout main](https://github.com/SergeyZh/RightLayout/tree/f9bbdb482355c3e287c92736bf43a5a97ea415e0) | `f9bbdb482355c3e287c92736bf43a5a97ea415e0` |
| Common ancestor of GlyphShift and the fork | `cdb5e3126550c6432cee421b20e7050537aff9a0` |
| Common ancestor of the public RightLayout main and the fork | `a80820807643118ac24144d5da6b06de2b1a4d70` |
| Last change of the early fork series examined against GlyphShift | `9625e46` |

The code retains the source [LICENSE](LICENSE). [NOTICE](NOTICE) credits Alex Chernysh
and Sergey Zhukov. Fork changes come from the public history at the linked pin,
including Sergey Zhukov's own changes and changes integrated in his repository
with the original Git author entries. This is a single source snapshot. The linked
history provides per-change attribution.

## Changes

| Disposition | Changes |
| --- | --- |
| Already in GlyphShift | Faster layout switching, stale Accessibility permission handling, host-specific correction, short-word settings, working-language limits, double Shift, held Enter, correction sound, and Settings cleanup from the early fork series. |
| Adapted here | Word validity and dictionary loading, correction guards, punctuation and hyphenated words, mixed-layout selection, lagging caret and host read-back, keyboard event ordering, terminal behavior and timing, rule-by-rule algorithm views with a playground, adaptation insight and reset, Secure Input status, the newest-first decision list, and related tests. |
| Adaptations to preserve GlyphShift behavior | Kept the original name, bundle identifier, update policy and locale values. Kept automatic correction in terminals, holding Enter and the correction sound off until the user turns them on; the fork's terminal test is changed accordingly. Replaced part of the material from pasted reports with synthetic values; some text from those reports remains in tests, comments and the algorithm note. Kept timing diagnostics without the fork’s new keystroke or report capture, and left out the tests of those parts. |
| Excluded from this snapshot | Fork CI, release automation and signing, publishing routes and fork branding. The local packaging script seals the app bundle and carries no installer hook that changes macOS security settings. The fork's installer choice that prefers a .dmg is not included, and neither are its test and the three tests for build-time version numbers. Bulk language model tables, Core ML model assets, corpus samples and downloaded/training assets need documented provenance and rights before transfer. |
| Sibling branches | Nine differing commits across seven live branches match the main patches under `git range-diff`. One additional branch equals main. Historical refs also resolve to ancestral or equivalent patches. |
