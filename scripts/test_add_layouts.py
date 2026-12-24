import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import add_layouts  # noqa: E402

US = {"id": "us", "language": "en", "name": "U.S.", "appleId": "com.apple.keylayout.US"}
NEW = {"id": "greek", "language": "el", "name": "Greek", "appleId": "com.apple.keylayout.Greek"}


class AddLayoutsTests(unittest.TestCase):
    def test_a_new_layout_is_added_under_each_key(self):
        current = {"layouts": [US], "map": {"KeyS": {"us": {"n": "s"}}}}
        added = add_layouts.merge(current, {"layouts": [NEW], "map": {"greek": {"KeyS": {"n": "σ"}}}})
        self.assertEqual(added, ["greek"])
        self.assertEqual(current["map"], {"KeyS": {"us": {"n": "s"}, "greek": {"n": "σ"}}})
        self.assertEqual(current["layouts"], [US, NEW])

    def test_a_layout_in_the_file_is_left_alone(self):
        current = {"layouts": [US], "map": {"KeyS": {"us": {"n": "s"}}}}
        added = add_layouts.merge(current, {"layouts": [US], "map": {"us": {"KeyS": {"n": "other"}}}})
        self.assertEqual(added, [])
        self.assertEqual(current["map"], {"KeyS": {"us": {"n": "s"}}})

    def test_writing_the_file_back_changes_nothing(self):
        text = add_layouts.LAYOUTS.read_text(encoding="utf-8")
        self.assertEqual(add_layouts.dump(json.loads(text)), text)


if __name__ == "__main__":
    unittest.main()
