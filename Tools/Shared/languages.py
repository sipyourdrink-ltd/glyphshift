"""The languages the training tools know, read from Tools/languages.json.

letters   every letter of the language in lower case. The order matters to the classifier: append, do not sort.
dropped   Unicode code points or ranges that can stand inside a word and are left out of it, such as vowel marks
layouts   ids in RightLayout/Sources/Resources/layouts.json
"""

import json
from dataclasses import dataclass
from pathlib import Path

LANGUAGES_FILE = Path(__file__).resolve().parents[1] / "languages.json"


@dataclass(frozen=True)
class Language:
    code: str
    name: str
    letters: str
    dropped: frozenset
    layouts: tuple

    def words(self, line):
        """The words of `line` in lower case, without the dropped marks."""
        word = []
        for character in line.lower():
            if character in self.letter_set:
                word.append(character)
            elif character not in self.dropped and word:
                yield "".join(word)
                word.clear()
        if word:
            yield "".join(word)

    def __post_init__(self):
        object.__setattr__(self, "letter_set", frozenset(self.letters))


def _characters(ranges):
    for item in ranges:
        first, _, last = item.partition("-")
        yield from map(chr, range(int(first, 16), int(last or first, 16) + 1))


def load(path=LANGUAGES_FILE):
    """All languages by code."""
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    return {
        code: Language(code, item["name"], item["letters"], frozenset(_characters(item["dropped"])), tuple(item["layouts"]))
        for code, item in data.items()
    }
