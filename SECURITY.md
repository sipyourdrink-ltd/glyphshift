<!-- Modified for GlyphShift, 2026. -->
# Security Policy

## Data Access

GlyphShift uses an active `CGEventTap`: it sees keyboard events, can hold or suppress them (while it replaces a word, or Enter while it checks the word before it), and types keys of its own. This is a sensitive macOS permission.

**What GlyphShift reads:**
- Key presses and releases, their timing, and the current keyboard layout
- Mouse clicks, drags and scrolling, to notice that the caret or selection may have changed
- The text, selection and caret of the focused field, through Accessibility
- The clipboard, when a correction or the hotkey has to copy or paste. The previous contents are normally put back afterwards. A clipboard manager may record what was there in between, and Universal Clipboard may carry it to your other devices.
- The identifiers and names of running and installed apps, for per-app settings, for choosing how to replace text, for learning and for statistics (statistics store the identifier, or a hash of it in strict privacy mode)

**What GlyphShift stores on your Mac:**
- Words you add to the user dictionary: `~/.rightlayout/user_dictionary.json`
- What it learned from the corrections you kept or undid, and usage statistics: `~/Library/Application Support/com.sipyourdrink.glyphshift`. No words or letters from what you type are stored there. Learned data is scores, counts and dates filed under salted hashes of the app's identifier, alone and combined with the kind of text (prose, code, URL) or the time of day. The salt is in the app's user defaults, so someone who can read both can test which apps the entries belong to. Turning learning off stops this data from being written and used; what was learned earlier stays until you reset it on the Adaptation page. Usage statistics have a separate switch.
- Settings: macOS user defaults
- In a build that carries the Core ML model uncompiled, a compiled copy of it: `~/Library/Caches/LayoutClassifier-<hash>.mlmodelc`

**Debug logs** are off by default. Each is turned on by an environment variable and writes to `~/.rightlayout`:

| Variable | File | Contents |
| --- | --- | --- |
| `RightLayout_DEBUG_LOG=1` | `debug.log` | How each word was decided |
| `RightLayout_RUNTIME_TRACE=1` (or `RIGHTLAYOUT_RUNTIME_TRACE=1`), with the variable above | `debug.log` | Timing and the steps of each replacement |
| `RightLayout_CORRECTION_LOG=1` | `corrections.jsonl` | Corrections from the word check and the hotkey, with the identifier of the app. Not every kind of correction is recorded |

The logs are meant to describe a word by its length and script, not to contain it. Read a log before you attach it to a report.

Separately from these files, the app writes diagnostic messages to the macOS unified log. Some include the identifier of the app you are typing in, in clear. Some include the typed word; macOS hides such values as `<private>` by default, and they become readable if private log data is enabled on the Mac.

**What GlyphShift does not do:**
- Send typed text, corrections or statistics over the network

Text is processed on your Mac. This version makes no network requests: no address for update checks is set.

## Reporting a Vulnerability

If you discover a security vulnerability in GlyphShift, please report it privately:

1. Email alex@alexchernysh.com
2. Or, if the repository's Security tab offers **Report a vulnerability**, open a [GitHub Security Advisory](https://github.com/sipyourdrink-ltd/glyphshift/security/advisories/new)

Please include:
- Description of the vulnerability
- Steps to reproduce
- Potential impact

Expected response time: within 48 hours.

## Responsible Disclosure

- Do not publicly disclose the vulnerability until a fix is available
- We will work with you to understand and resolve the issue
- Credit will be given to the reporter (unless they prefer to remain anonymous)
