#!/usr/bin/env python3
"""Converts a model from train.py to Core ML and checks that both give the same answers.

    python3 Tools/CoreMLTrainer/export.py --model data/model.pt --output data/LayoutClassifier.mlmodel

Runs on a Mac: only there can the converted model be checked.
"""

import argparse
import sys

import coremltools as ct
import numpy as np
import torch

from labels import SWIFT, app_lists
from model import INPUT_LENGTH, LayoutClassifier


def largest_difference(model, converted, characters, samples=100):
    """The largest difference between the probabilities of the two models, on random input."""
    worst = 0.0
    for row in torch.randint(0, characters, (samples, 1, INPUT_LENGTH)):
        with torch.no_grad():
            expected = torch.softmax(model(row), dim=1).numpy()
        scores = converted.predict({"input_ids": row.numpy().astype(np.int32)})["classLogits"].astype(np.float64)
        scores = np.exp(scores - scores.max())
        worst = max(worst, float(np.abs(expected - scores / scores.sum()).max()))
    return worst


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--model", required=True)
    parser.add_argument("--output", required=True)
    args = parser.parse_args()

    saved = torch.load(args.model, map_location="cpu", weights_only=True)
    alphabet, classes = saved["alphabet"], saved["classes"]
    model = LayoutClassifier(len(alphabet) + 1, len(classes))
    model.load_state_dict(saved["state"])
    model.eval()

    example = torch.zeros((1, INPUT_LENGTH), dtype=torch.long)
    converted = ct.convert(
        torch.jit.trace(model, example),
        inputs=[ct.TensorType(name="input_ids", shape=example.shape, dtype=np.int32)],
        outputs=[ct.TensorType(name="classLogits")],
        convert_to="neuralnetwork",  # the app loads a single .mlmodel file
    )
    converted.short_description = "Tells in which language and layout a text was typed"
    converted.user_defined_metadata.update({"alphabet": alphabet, "classes": ",".join(classes)})
    difference = largest_difference(model, converted, len(alphabet) + 1)
    if difference > 0.01:
        sys.exit(f"The converted model differs from the trained one by {difference:.4f}; not saved")
    converted.save(args.output)
    print(f"Saved {args.output}, largest difference {difference:.6f}")

    if (alphabet, classes) != app_lists():
        print(f"The app cannot use this model yet: `alphabet` and `classLabels` in\n{SWIFT}\n"
              f"have to be the lists the model was trained with:\n{alphabet}\n{', '.join(classes)}")


if __name__ == "__main__":
    main()
