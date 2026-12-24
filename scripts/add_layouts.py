#!/usr/bin/env python3
"""Adds new keyboard layouts to RightLayout/Sources/Resources/layouts.json.

Add the layout to `targetLayouts` in scripts/generate_layouts.swift, then run

    python3 scripts/add_layouts.py

Layouts already in the file are left as they are: what macOS reports for some keys
depends on its version, and some characters were corrected by hand.
"""

import json
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LAYOUTS = ROOT / "RightLayout/Sources/Resources/layouts.json"


def merge(current, generated):
    """Adds the layouts of `generated` (layout -> key) that `current` (key -> layout) lacks."""
    known = {layout["id"] for layout in current["layouts"]}
    added = [layout for layout in generated["layouts"] if layout["id"] not in known]
    for layout in added:
        current["layouts"].append(layout)
        for key, characters in generated["map"][layout["id"]].items():
            current["map"].setdefault(key, {})[layout["id"]] = characters
    return [layout["id"] for layout in added]


def dump(data):
    """The text of layouts.json, in the formatting the file already has."""
    return json.dumps(data, indent=2, ensure_ascii=False, sort_keys=True).replace("/", "\\/")


def main():
    output = subprocess.run(
        ["xcrun", "swift", str(ROOT / "scripts/generate_layouts.swift")],
        check=True, stdout=subprocess.PIPE, text=True,
    ).stdout
    current = json.loads(LAYOUTS.read_text(encoding="utf-8"))
    added = merge(current, json.loads(output))
    if added:
        LAYOUTS.write_text(dump(current), encoding="utf-8")
    print("Added: " + ", ".join(added) if added else "No new layouts")


if __name__ == "__main__":
    main()
