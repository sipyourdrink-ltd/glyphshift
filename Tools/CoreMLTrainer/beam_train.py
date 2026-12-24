#!/usr/bin/env python3
"""Runs train.py on a rented GPU at Beam (https://www.beam.cloud). It costs money while it runs.

Run it in this folder: Beam uploads the folder it is started from.

    cd Tools/CoreMLTrainer
    python3 beam_train.py --langs ru,en,he

The data has to be in the volume first, see docs/training-models.md.
"""

import argparse

from beam import Image, Volume, function

VOLUME = "glyphshift-training"
FOLDER = "./volume"


@function(
    name="glyphshift-train",
    cpu=2,
    memory="8Gi",
    gpu="RTX4090",
    image=Image(python_version="python3.11").add_python_packages(["torch==2.8.0", "numpy"]),
    volumes=[Volume(name=VOLUME, mount_path=FOLDER)],
    timeout=3 * 60 * 60,  # an upper limit for the bill
    retries=0,
)
def train_on_beam(alphabet, classes, epochs, batch):
    from train import train

    return train(FOLDER, f"{FOLDER}/model.pt", alphabet, classes, epochs=epochs, batch=batch)


def main():
    from labels import alphabet, classes

    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--langs", required=True, help="The same as for generate_data.py")
    parser.add_argument("--epochs", type=int, default=40)
    parser.add_argument("--batch", type=int, default=4096)
    args = parser.parse_args()
    codes = args.langs.split(",")
    print(train_on_beam.remote(alphabet(codes), classes(codes), args.epochs, args.batch))


if __name__ == "__main__":
    main()
