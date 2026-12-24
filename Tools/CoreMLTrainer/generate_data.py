#!/usr/bin/env python3
"""Makes training data for the layout classifier from word lists and layouts.json.

    python3 Tools/CoreMLTrainer/generate_data.py --langs ru,en,he,ar --words corpus --output data

Reads <words>/<lang>_unigrams.tsv from train_unigrams.py. Writes <output>/train.csv and <output>/validation.csv.
Of the less common words, one in ten goes to the validation file only, so the accuracy is measured on words the
model has not seen.
"""

import argparse
import csv
import json
import random
import unicodedata
import zlib
from itertools import accumulate
from pathlib import Path

from labels import ROOT, classes, languages

LAYOUTS = ROOT / "RightLayout/Sources/Resources/layouts.json"
COMMON = 1000  # so many of the most common words of a language are always trained on


def read_words(path, limit):
    """Words with weights. The square root of the count keeps the most common words from taking over."""
    words = []
    with open(path, encoding="utf-8") as file:
        for line in file:
            word, count = line.rstrip("\n").split("\t")
            words.append((word, float(count) ** 0.5))
            if len(words) == limit:
                break
    return words


def held_out(word):
    return zlib.crc32(word.encode("utf-8")) % 10 == 0


def split(words, name="The word list"):
    """The words to train on and the words to validate on. `words` starts with the most common one."""
    kept = [rank >= COMMON and held_out(word) for rank, (word, _) in enumerate(words)]
    if not any(kept):
        raise SystemExit(f"{name} has {len(words)} words, too few to keep some for validation: "
                         f"the {COMMON} most common ones are always trained on")
    return [w for w, k in zip(words, kept) if not k], [w for w, k in zip(words, kept) if k]


class Sampler:
    def __init__(self, words):
        self.words = [word for word, _ in words]
        self.limits = list(accumulate(weight for _, weight in words))

    def pick(self, rng):
        return rng.choices(self.words, cum_weights=self.limits)[0]


def accents(character):
    """What a dead key adds to the next letter, such as the accent of the Greek key ΄. Empty for other keys."""
    parts = unicodedata.normalize("NFKD", character)
    return parts[1:] if parts[0] == " " else ""


def with_accents(character, marks):
    """The one letter that a dead key and `character` make, or None."""
    letter = unicodedata.normalize("NFC", character + marks)
    return letter if marks and len(letter) == 1 else None


def key_table(keys, typed, seen):
    """What the keys that type a text on layout `typed` give on layout `seen`: {text: other text}."""
    table = {}
    for shift in ("n", "s"):
        for key in keys.values():
            source = key.get(typed, {}).get(shift)
            row = key.get(seen, {})
            target = row.get(shift) or row.get("n")
            if source and target:
                table.setdefault(source, target)
    # A dead key and the key after it make one letter, on either layout.
    for dead, dead_target in list(table.items()):
        for source, target in list(table.items()) if accents(dead) or accents(dead_target) else ():
            if letter := with_accents(source, accents(dead)):
                table.setdefault(letter, dead_target + target)
            if letter := with_accents(target, accents(dead_target)):
                table.setdefault(dead + source, letter)
    return table


def retype(text, table):
    """`text` typed with the same keys on the other layout, or None when a letter of it has no key.

    One key can type two letters, so try those first.
    """
    longest = max(map(len, table), default=1)
    out, i = [], 0
    while i < len(text):
        for size in range(min(longest, len(text) - i), 0, -1):
            if text[i:i + size] in table:
                out.append(table[text[i:i + size]])
                i += size
                break
        else:
            if text[i] != " ":
                return None
            out.append(" ")
            i += 1
    return "".join(out)


def capitalize(text, rng):
    chance = rng.random()
    return text.upper() if chance < 0.03 else text[:1].upper() + text[1:] if chance < 0.18 else text


def mistype(text, rng):
    """Swaps, drops or doubles one character."""
    i = rng.randrange(len(text))
    kind = rng.choice(("swap", "drop", "double"))
    if kind == "swap":
        return text[:i] + text[i + 1:i + 2] + text[i] + text[i + 2:]
    return text[:i] + text[i + 1:] if kind == "drop" and len(text) > 2 else text[:i] + text[i] + text[i:]


def check_keys(words, table, what):
    """A message that names the letters without a key, or None. Stops when many words have one: the samples would
    not be like real text."""
    lost = {word: weight for word, weight in words if retype(word, table) is None}
    if not lost:
        return None
    share = sum(lost.values()) / sum(weight for _, weight in words)
    letters = sorted({c for word in lost for c in word if retype(c, table) is None})
    message = f"{share:.1%} of the words of {what} have a letter without a key: {' '.join(letters)}"
    if share > 0.1:
        raise SystemExit(message)
    return f"{message}. They are left out."


def samples(count, names, samplers, tables, plain, typos, rng):
    """`plain` is the share of text typed in the right layout."""
    right = [name for name in names if "_from_" not in name]
    wrong = [name for name in names if "_from_" in name]
    for _ in range(count):
        name = rng.choice(right if rng.random() < plain else wrong)
        language, _, layout = name.partition("_from_")
        table = rng.choice(tables[language, layout]) if layout else None
        sample = None
        while sample is None:
            text = " ".join(samplers[language].pick(rng) for _ in range(rng.randint(1, 3)))
            text = capitalize(text, rng)
            if rng.random() < typos:
                text = mistype(text, rng)
            sample = retype(text, table) if table else text
        yield sample, name


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--langs", default="ru,en,he", help="Languages in this order (default: ru,en,he)")
    parser.add_argument("--words", type=Path, required=True, help="Folder with <lang>_unigrams.tsv")
    parser.add_argument("--output", type=Path, required=True, help="Folder for the two files")
    parser.add_argument("--count", type=int, default=2_000_000, help="Training samples (default: 2000000)")
    parser.add_argument("--top", type=int, default=100_000, help="Words per language (default: 100000)")
    parser.add_argument("--plain", type=float, default=0.5, help="Share typed in the right layout (default: 0.5)")
    parser.add_argument("--typos", type=float, default=0.1, help="Share of training samples with a typo (default: 0.1)")
    parser.add_argument("--layouts", type=Path, default=LAYOUTS)
    parser.add_argument("--seed", type=int, default=1)
    args = parser.parse_args()

    known, codes = languages.load(), args.langs.split(",")
    unknown = [code for code in codes if code not in known]
    if unknown or len(codes) < 2:
        raise SystemExit(f"Name two or more of {', '.join(known)}, or add {unknown} to Tools/languages.json")
    data = json.loads(args.layouts.read_text(encoding="utf-8"))
    have = {layout["id"] for layout in data["layouts"]}
    layouts = {code: [layout for layout in known[code].layouts if layout in have] for code in codes}
    for code in codes:
        if not layouts[code]:
            raise SystemExit(f"layouts.json has none of {', '.join(known[code].layouts)}: "
                             "add them first, see step 2 of docs/adding-a-language.md")
    tables = {(a, b): [key_table(data["map"], x, y) for x in layouts[a] for y in layouts[b]]
              for a in codes for b in codes if a != b}

    words = {code: read_words(args.words / f"{code}_unigrams.tsv", args.top) for code in codes}
    parts = {code: split(words[code], f"{code}_unigrams.tsv") for code in codes}
    notes = {}  # a dictionary keeps the order and drops repeats
    for a in codes:
        for b in codes:
            for table, layout in zip(tables.get((a, b), ()), (x for x in layouts[a] for _ in layouts[b])):
                notes[check_keys(words[a], table, f"{known[a].name} on the layout {layout}")] = True
    for note in filter(None, notes):
        print(note)
    args.output.mkdir(parents=True, exist_ok=True)
    rng = random.Random(args.seed)
    for part, (name, count, typos) in enumerate((("train", args.count, args.typos), ("validation", args.count // 10, 0))):
        samplers = {code: Sampler(parts[code][part]) for code in codes}
        with open(args.output / f"{name}.csv", "w", encoding="utf-8", newline="") as file:
            writer = csv.writer(file)
            writer.writerow(("text", "label"))
            writer.writerows(samples(count, classes(codes), samplers, tables, args.plain, typos, rng))
        print(f"{count} samples in {args.output / name}.csv")
    (args.output / "languages.json").write_text(json.dumps(codes) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
