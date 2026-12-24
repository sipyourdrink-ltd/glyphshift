"""The characters and the classes of the layout classifier, in the order the app expects.

The app has the same two lists in RightLayout/Sources/Core/CoreMLLayoutClassifier.swift. A model trained with
other lists gives wrong answers there without any error, so export.py compares them.
"""

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Tools/Shared"))

import languages  # noqa: E402

SWIFT = ROOT / "RightLayout/Sources/Core/CoreMLLayoutClassifier.swift"
LATIN = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890 -=[]\\;',./`!@#$%^&*()_+{}|:\"<>?~"
FIRST = ["ru", "en", "he", "ru_from_en", "he_from_en", "en_from_ru", "en_from_he", "he_from_ru", "ru_from_he"]


def alphabet(codes):
    """Latin letters, digits and signs, then the letters of each other language, capitals after small letters."""
    known, text = languages.load(), LATIN
    for code in codes:
        if code != "en":
            letters = known[code].letters
            capitals = "".join(letter.upper() for letter in letters if len(letter.upper()) == 1 and letter.upper() != letter)
            text += "".join(c for c in letters + capitals if c not in text)
    return "".join(dict.fromkeys(text))


def classes(codes):
    """`ru`: Russian as typed. `ru_from_en`: Russian typed on an English layout."""
    every = [*codes, *(f"{a}_from_{b}" for a in codes for b in codes if a != b)]
    return [c for c in FIRST if c in every] + [c for c in every if c not in FIRST]


def app_lists(swift=SWIFT):
    """The alphabet and the classes written in the app."""
    source = Path(swift).read_text(encoding="utf-8")

    def strings(name, end):
        block = source.split(f"static let {name} =", 1)[1].split(end, 1)[0]
        return [json.loads(literal) for literal in re.findall(r'"(?:[^"\\]|\\.)*"', block)]

    return "".join(strings("alphabet", "private static")), strings("classLabels", "]\n")
