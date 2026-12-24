#!/usr/bin/env python3
"""Trains the layout classifier on the files from generate_data.py.

    python3 Tools/CoreMLTrainer/train.py --data data --output data/model.pt

Uses an NVIDIA GPU or the GPU of an Apple silicon Mac when there is one. beam_train.py runs the same on Beam.
"""

import argparse
import csv
import json
import time
from pathlib import Path

import torch
from torch import nn

from model import INPUT_LENGTH, LayoutClassifier


def read(path, alphabet, classes):
    """The samples as two tensors: character numbers and class numbers."""
    number, label = {c: i + 1 for i, c in enumerate(alphabet)}, {name: i for i, name in enumerate(classes)}
    inputs, labels = [], []
    with open(path, encoding="utf-8", newline="") as file:
        for text, name in list(csv.reader(file))[1:]:
            codes = [number.get(c, 0) for c in text[:INPUT_LENGTH]]
            inputs.append(codes + [0] * (INPUT_LENGTH - len(codes)))
            labels.append(label[name])
    return torch.tensor(inputs), torch.tensor(labels)


def table(model, inputs, labels, count, batch, device):
    """How often each class (row) was taken for each class (column)."""
    model.eval()
    counts = torch.zeros(count, count, dtype=torch.long)
    with torch.no_grad():
        for start in range(0, len(inputs), batch):
            guess = model(inputs[start:start + batch].to(device)).argmax(dim=1).cpu()
            counts += torch.bincount(labels[start:start + batch] * count + guess, minlength=count * count).view(count, count)
    return counts


def report(counts, classes):
    """Accuracy, and the two errors people notice. The first one matters most: the app changes a correct word."""
    wrong = torch.tensor(["_from_" in name for name in classes])
    harm = counts[~wrong][:, wrong].sum().item() / max(1, counts[~wrong].sum().item())
    miss = counts[wrong][:, ~wrong].sum().item() / max(1, counts[wrong].sum().item())
    return {
        "accuracy": counts.diag().sum().item() / counts.sum().item(),
        "correct text taken for a wrong layout": harm,
        "wrong layout taken for correct text": miss,
        "by class": {name: counts[i, i].item() / max(1, counts[i].sum().item()) for i, name in enumerate(classes)},
    }


def train(data, output, alphabet, classes, epochs=40, batch=1024, rate=1e-3, patience=6, seed=1):
    """Trains until the accuracy stops growing for `patience` epochs. Saves the best model and returns its report."""
    torch.manual_seed(seed)
    device = "cuda" if torch.cuda.is_available() else "mps" if torch.backends.mps.is_available() else "cpu"
    inputs, labels = read(Path(data) / "train.csv", alphabet, classes)
    seen, truth = read(Path(data) / "validation.csv", alphabet, classes)
    print(f"{len(inputs)} samples, {len(seen)} for validation, {len(classes)} classes, on {device}", flush=True)
    model = LayoutClassifier(len(alphabet) + 1, len(classes)).to(device)
    loss_of = nn.CrossEntropyLoss(label_smoothing=0.1)
    optimizer = torch.optim.AdamW(model.parameters(), lr=rate, weight_decay=0.01)
    steps = epochs * (len(inputs) // batch + 1)
    schedule = torch.optim.lr_scheduler.OneCycleLR(optimizer, max_lr=rate, total_steps=steps, pct_start=0.1)

    best, waited = None, 0
    for epoch in range(1, epochs + 1):
        model.train()
        began, total = time.time(), 0.0
        order = torch.randperm(len(inputs))
        for start in range(0, len(order), batch):
            rows = order[start:start + batch]
            if len(rows) < 2:  # batch normalization needs two
                continue
            loss = loss_of(model(inputs[rows].to(device)), labels[rows].to(device))
            optimizer.zero_grad()
            loss.backward()
            nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            optimizer.step()
            schedule.step()
            total += loss.item() * len(rows)
        result = report(table(model, seen, truth, len(classes), batch, device), classes)
        print(f"epoch {epoch}: loss {total / len(order):.4f}, accuracy {result['accuracy']:.4f}, "
              f"{time.time() - began:.0f} s", flush=True)
        if best is None or result["accuracy"] > best["accuracy"]:
            best, waited = {**result, "epoch": epoch}, 0
            state = {name: value.cpu() for name, value in model.state_dict().items()}
            torch.save({"state": state, "alphabet": alphabet, "classes": classes, "report": best}, output)
        else:
            waited += 1
            if waited >= patience:
                break
    print(json.dumps(best, indent=2, ensure_ascii=False))
    return best


def main():
    from labels import alphabet, classes

    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--data", type=Path, required=True, help="Folder from generate_data.py")
    parser.add_argument("--output", type=Path, required=True, help="The trained model, a .pt file")
    parser.add_argument("--epochs", type=int, default=40)
    parser.add_argument("--batch", type=int, default=1024)
    args = parser.parse_args()
    codes = json.loads((args.data / "languages.json").read_text(encoding="utf-8"))
    train(args.data, args.output, alphabet(codes), classes(codes), epochs=args.epochs, batch=args.batch)


if __name__ == "__main__":
    main()
