#!/usr/bin/env python3
"""Downloads Wikipedia articles in one language as plain text, one paragraph per line.

    python3 Tools/Shared/download_corpus.py --lang ar --articles 100000 --output corpus/ar.txt

Reads the dataset `wikimedia/wikipedia` on Hugging Face without an account. Next to the text it writes
<output>.source.json with the source, the snapshot and the licence: a model built from the text needs them.
"""

import argparse
import json
import os
import sys
from datetime import date
from pathlib import Path

DATASET = "wikimedia/wikipedia"


def write_corpus(articles, output, limit):
    """Writes the paragraphs of up to `limit` articles. Returns the number of articles and of characters."""
    count = characters = 0
    with open(output, "w", encoding="utf-8") as file:
        for article in articles:
            if count >= limit:
                break
            for line in article["text"].splitlines():
                line = " ".join(line.split())
                if line:
                    file.write(line + "\n")
                    characters += len(line)
            count += 1
            if count % 10_000 == 0:
                print(f"  {count} articles", flush=True)
    return count, characters


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--lang", required=True, help="Wikipedia language code, such as ar")
    parser.add_argument("--articles", type=int, default=100_000, help="How many articles to take (default: 100000)")
    parser.add_argument("--snapshot", default="20231101", help="Snapshot of the dataset (default: 20231101)")
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()

    from datasets import load_dataset  # not needed by the tests

    articles = load_dataset(DATASET, f"{args.snapshot}.{args.lang}", split="train", streaming=True)
    # The articles come in the order they were created. Mix them, so that a part is not only the oldest ones.
    articles = articles.shuffle(seed=1, buffer_size=min(args.articles, 10_000))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    count, characters = write_corpus(articles, args.output, args.articles)
    if not count:
        sys.exit(f"No articles for {args.lang}")
    source = {
        "source": f"https://huggingface.co/datasets/{DATASET}",
        "config": f"{args.snapshot}.{args.lang}",
        "licence": "CC BY-SA 4.0 and GFDL, see https://dumps.wikimedia.org/legal.html",
        "articles": count,
        "characters": characters,
        "downloaded": date.today().isoformat(),
    }
    Path(f"{args.output}.source.json").write_text(json.dumps(source, indent=2) + "\n", encoding="utf-8")
    print(f"{count} articles, {characters} characters in {args.output}", flush=True)
    # The files are written. A normal exit can wait forever for the threads that still read the dataset.
    os._exit(0)


if __name__ == "__main__":
    main()
