#!/usr/bin/env python3
"""Tests of the training tools. Run: python3 Tools/test_training_tools.py

The tests of the model itself are skipped when PyTorch is not installed. Nothing is downloaded.
"""

import importlib.util
import json
import random
import sys
import tempfile
import unittest
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
sys.path[:0] = [str(TOOLS / name) for name in ("Shared", "NgramTrainer", "CoreMLTrainer")]

import download_corpus  # noqa: E402
import generate_data  # noqa: E402
import labels  # noqa: E402
import languages  # noqa: E402
import train_ngrams  # noqa: E402
import train_unigrams  # noqa: E402

KEYS = {
    "KeyG": {"us": {"n": "g", "s": "G"}, "ru": {"n": "п", "s": "П"}, "ar": {"n": "ل", "s": "لأ"}},
    "KeyB": {"us": {"n": "b", "s": "B"}, "ru": {"n": "и", "s": "И"}, "ar": {"n": "لا"}},
    "KeyH": {"us": {"n": "h", "s": "H"}, "ru": {"n": "р", "s": "Р"}, "ar": {"n": "ا"}},
}
# On the Greek layout ΄ and ¨ are dead keys.
GREEK = {
    "KeyA": {"us": {"n": "a", "s": "A"}, "ru": {"n": "ф", "s": "Ф"}, "el": {"n": "α", "s": "Α"}},
    "KeyI": {"us": {"n": "i", "s": "I"}, "ru": {"n": "ш", "s": "Ш"}, "el": {"n": "ι", "s": "Ι"}},
    "KeyE": {"us": {"n": "e", "s": "E"}, "ru": {"n": "у", "s": "У"}, "el": {"n": "ε", "s": "Ε"}},
    "KeyR": {"us": {"n": "r", "s": "R"}, "ru": {"n": "к", "s": "К"}, "el": {"n": "ρ", "s": "Ρ"}},
    "KeyW": {"us": {"n": "w", "s": "W"}, "ru": {"n": "ц", "s": "Ц"}, "el": {"n": "ς", "s": "΅"}},
    "Semicolon": {"us": {"n": ";", "s": ":"}, "ru": {"n": "ж", "s": "Ж"}, "el": {"n": "΄", "s": "¨"}},
}


class Languages(unittest.TestCase):
    def test_letters_are_small_and_occur_once(self):
        for language in languages.load().values():
            self.assertEqual(len(language.letters), len(language.letter_set), language.code)
            self.assertEqual(language.letters, language.letters.lower(), language.code)
            self.assertFalse(language.letter_set & language.dropped, language.code)

    def test_words(self):
        known = languages.load()
        self.assertEqual(list(known["ru"].words("Ёлка, ёж-2 и cat")), ["ёлка", "ёж", "и"])
        self.assertEqual(list(known["he"].words("שָׁלוֹם בית־ספר")), ["שלום", "בית", "ספר"])
        self.assertEqual(list(known["ar"].words("مُحَمَّد، كتـــاب")), ["محمد", "كتاب"])


class WordLists(unittest.TestCase):
    def test_word_list_and_trigrams(self):
        with tempfile.TemporaryDirectory() as folder:
            corpus = Path(folder, "ar.txt")
            corpus.write_text("كتاب كتاب قلم\nكتاب book\n", encoding="utf-8")
            counts = train_unigrams.train_unigrams(str(corpus), "ar", 10, 2, 100, 100)
            self.assertEqual(counts, {"كتاب": 3, "قلم": 1})
            model = train_ngrams.train_model(str(corpus), "ar")
            self.assertIn("كتا", model["trigrams"])
            self.assertFalse([t for t in model["trigrams"] if not set(t) <= languages.load()["ar"].letter_set])

    def test_corpus_has_one_paragraph_per_line(self):
        with tempfile.TemporaryDirectory() as folder:
            output = Path(folder, "xx.txt")
            articles = [{"text": "One  two\n\nThree"}, {"text": "Four"}, {"text": "Five"}]
            self.assertEqual(download_corpus.write_corpus(articles, output, 2), (2, 16))
            self.assertEqual(output.read_text(encoding="utf-8"), "One two\nThree\nFour\n")


class Data(unittest.TestCase):
    def test_retype(self):
        table = generate_data.key_table
        self.assertEqual(generate_data.retype("Прип", table(KEYS, "ru", "us")), "Ghbg")
        self.assertEqual(generate_data.retype("Gb", table(KEYS, "us", "ru")), "Пи")
        # One key types two letters: لا is KeyB, not KeyG and KeyH.
        self.assertEqual(generate_data.retype("لال", table(KEYS, "ar", "us")), "bg")
        # Shift gives nothing on that key of the other layout: the small letter is used.
        self.assertEqual(generate_data.retype("BH", table(KEYS, "us", "ar")), "لاا")
        # A letter without a key: this text cannot be typed on that layout.
        self.assertIsNone(generate_data.retype("гриб", table(KEYS, "ru", "us")))

    def test_dead_keys(self):
        table = generate_data.key_table
        self.assertEqual(generate_data.retype("αέρας Έαρ", table(GREEK, "el", "us")), "a;eraw ;Ear")
        self.assertEqual(generate_data.retype("ϊΐ", table(GREEK, "el", "us")), ":iWi")
        # Typed on the Greek layout, a letter on a dead key joins the next one when the two make a letter.
        self.assertEqual(generate_data.retype("жук", table(GREEK, "ru", "el")), "έρ")
        self.assertEqual(generate_data.retype("жк", table(GREEK, "ru", "el")), "΄ρ")

    def test_layouts_of_the_app(self):
        data = json.loads(generate_data.LAYOUTS.read_text(encoding="utf-8"))
        table = generate_data.key_table
        self.assertEqual(generate_data.retype("привет", table(data["map"], "russianwin", "us")), "ghbdtn")
        self.assertEqual(generate_data.retype("hello", table(data["map"], "us", "russianwin")), "руддщ")
        self.assertEqual(generate_data.retype("שלום", table(data["map"], "hebrew", "us")), "akuo")

    def test_samples(self):
        words = [(word, 1.0) for word in ("прип", "пир", "рип", "гриб")]
        english = [(word, 1.0) for word in ("bhg", "hgb")]
        samplers = {"ru": generate_data.Sampler(words), "en": generate_data.Sampler(english)}
        tables = {("ru", "en"): [generate_data.key_table(KEYS, "ru", "us")], ("en", "ru"): [generate_data.key_table(KEYS, "us", "ru")]}
        rows = list(generate_data.samples(500, labels.classes(["ru", "en"]), samplers, tables, 0.5, 0.2, random.Random(1)))
        self.assertEqual({label for _, label in rows}, {"ru", "en", "ru_from_en", "en_from_ru"})
        for text, label in rows:
            latin = any(c in labels.LATIN[:52] for c in text)
            self.assertEqual(latin, label in ("en", "ru_from_en"), (text, label))

    def test_split(self):
        words = [(f"word{i}", 1.0) for i in range(6000)]
        train, validation = generate_data.split(words)
        self.assertEqual(sorted(train + validation), sorted(words))
        self.assertAlmostEqual(len(validation) / (len(words) - generate_data.COMMON), 0.1, delta=0.02)
        self.assertFalse(set(words[:generate_data.COMMON]) & set(validation))
        for short in ([], words[:generate_data.COMMON]):
            with self.assertRaisesRegex(SystemExit, f"^el_unigrams.tsv has {len(short)} words, too few"):
                generate_data.split(short, "el_unigrams.tsv")

    def test_it_names_letters_without_a_key_and_stops_when_many_words_have_one(self):
        table = generate_data.key_table(KEYS, "ru", "us")
        self.assertIsNone(generate_data.check_keys([("пир", 1.0)], table, "Russian"))
        self.assertEqual(generate_data.check_keys([("пир", 95.0), ("гриб", 5.0)], table, "Russian"),
                         "5.0% of the words of Russian have a letter without a key: б г. They are left out.")
        with self.assertRaisesRegex(SystemExit, "20.0% .*: б г$"):
            generate_data.check_keys([("пир", 8.0), ("гриб", 2.0)], table, "Russian")


class Labels(unittest.TestCase):
    def test_the_app_has_the_same_lists(self):
        codes = ["ru", "en", "he"]
        self.assertEqual((labels.alphabet(codes), labels.classes(codes)), labels.app_lists())

    def test_a_new_language_comes_last(self):
        old, new = ["ru", "en", "he"], ["ru", "en", "he", "ar"]
        self.assertTrue(labels.alphabet(new).startswith(labels.alphabet(old)))
        self.assertEqual(labels.classes(new)[:9], labels.classes(old))
        self.assertEqual(len(set(labels.classes(new))), 16)


@unittest.skipUnless(importlib.util.find_spec("torch"), "PyTorch is not installed")
class Model(unittest.TestCase):
    def test_it_learns_and_saves_what_the_export_needs(self):
        import torch
        import train

        rng = random.Random(1)
        with tempfile.TemporaryDirectory() as folder:
            for name, count in (("train", 600), ("validation", 100)):
                rows = [(rng.choice("абв") * rng.randint(2, 6), "ru") if rng.random() < 0.5 else (rng.choice("abc") * rng.randint(2, 6), "en")
                        for _ in range(count)]
                Path(folder, f"{name}.csv").write_text("text,label\n" + "".join(f"{a},{b}\n" for a, b in rows), encoding="utf-8")
            output = Path(folder, "model.pt")
            alphabet, classes = labels.alphabet(["ru", "en"]), labels.classes(["ru", "en"])
            result = train.train(folder, output, alphabet, classes, epochs=4, batch=64)
            self.assertGreater(result["accuracy"], 0.9)
            saved = torch.load(output, weights_only=True)
            self.assertEqual((saved["alphabet"], saved["classes"]), (alphabet, classes))

    def test_the_report_counts_changed_correct_words(self):
        import torch
        import train

        counts = torch.tensor([[8, 0, 2, 0], [0, 10, 0, 0], [1, 0, 9, 0], [0, 0, 0, 10]])
        result = train.report(counts, ["ru", "en", "ru_from_en", "en_from_ru"])
        self.assertAlmostEqual(result["accuracy"], 37 / 40)
        self.assertAlmostEqual(result["correct text taken for a wrong layout"], 2 / 20)
        self.assertAlmostEqual(result["wrong layout taken for correct text"], 1 / 20)


if __name__ == "__main__":
    unittest.main()
