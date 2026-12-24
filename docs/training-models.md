# Training the language models

GlyphShift works without these files, but recognizes fewer words. There are three kinds:

| File | What it is for | Needs a GPU |
| --- | --- | --- |
| `<lang>_unigrams.tsv` | word list with counts: is this a word? | no |
| `<lang>_trigrams.json` | how likely three letters in a row are | no |
| `LayoutClassifier.mlmodel` | one small neural network for all languages: which language, typed in which layout? | helps |

For a new language, make the first two. The classifier knows only the languages it was trained with and can come
later. Until then the app has to skip it for the new language, see
[step 1 of the language guide](adding-a-language.md#step-1-describe-languages-as-data).

The files are part of the app. Nothing has to be hosted, and typed text never leaves the Mac. A rented GPU is
used only to train the classifier.

## Set up

In the root of the repository, with Python 3.10 to 3.13 (on an Intel Mac everything except the classifier, step 3, works):

```sh
python3 -m venv .venv
source .venv/bin/activate
pip install -r Tools/requirements.txt
python3 Tools/test_training_tools.py
```

The languages are in `Tools/languages.json`. Arabic and Greek are there already. For another one, add its
letters, the marks to leave out of words, and its layouts.

## 1. Get text

```sh
python3 Tools/Shared/download_corpus.py --lang ar --articles 100000 --output corpus/ar.txt
```

This takes Wikipedia articles from Hugging Face; no account is needed. `corpus/ar.txt.source.json` records the
source, the snapshot and the licence.

Wikipedia has few everyday words. Any other UTF-8 text works too, one sentence per line, when its licence
allows sharing what is made from it. [Tatoeba](https://tatoeba.org/en/downloads) has short everyday sentences
under CC BY 2.0. Never use text that you or someone else typed privately.

## 2. Make the word list and the trigrams

```sh
python3 Tools/NgramTrainer/train_unigrams.py --lang ar --input corpus/ar.txt --output corpus/ar_unigrams.tsv
python3 Tools/NgramTrainer/train_ngrams.py --lang ar --input corpus/ar.txt --output corpus/ar_trigrams.json
```

Read the first few hundred words of the list. Names of websites, single letters and words of another language
mean that the text needs cleaning. Words the text misses go into `Tools/NgramTrainer/extra_words/ar.txt`.

To use the files, copy them to `RightLayout/Sources/Resources/LanguageModels/` and build the app. It loads the files
of a new language only after steps 1 and 2 of the [language guide](adding-a-language.md).

## 3. Train the classifier

Do step 2 for every language the classifier should know. Their layouts have to be in `layouts.json`, see
[step 2 of the language guide](adding-a-language.md#step-2-add-the-language). Then make the samples:

```sh
python3 Tools/CoreMLTrainer/generate_data.py --langs ru,en,he,ar --words corpus --output data
```

Half of them are words typed in the right layout, half in a wrong one. The 1,000 most common words of each language
are always trained on. Of the others, one in ten is kept for validation, so the result is measured on words the
model has not seen.

Letters typed with a dead key, such as `ά` in Greek, are handled. Words with a letter that a layout has no key for
are left out for that layout. The script names these letters, and stops when more than a tenth of the words have one.

### On your own computer

```sh
python3 Tools/CoreMLTrainer/train.py --data data --output data/model.pt
```

It uses the GPU of an Apple silicon Mac or an NVIDIA GPU when there is one. Try it on a small set first, with
`--count 300000` for `generate_data.py` and `--epochs 3` for `train.py`: that took 7 minutes on an M1 Pro. The
defaults, 2,000,000 samples and up to 40 epochs, can take ten hours there, which is where a rented GPU helps.

That small run with Russian, English, Hebrew and Arabic reached an accuracy of 96.1%, and took 1.5% of correct
text for a wrong layout. It shows that the steps work; it is not a model to ship.

### On a rented GPU

[Beam](https://www.beam.cloud) runs a Python function on a GPU and bills for the time it runs. You need an
account of your own; look at the [prices](https://www.beam.cloud/pricing) first.

```sh
pip install beam-client
beam login
beam volume create glyphshift-training
beam cp data/train.csv beam://glyphshift-training/
beam cp data/validation.csv beam://glyphshift-training/
cd Tools/CoreMLTrainer
python3 beam_train.py --langs ru,en,he,ar
cd ../..
beam cp beam://glyphshift-training/model.pt data/model.pt
```

- Give `--langs` the same languages in the same order as in `generate_data.py`.
- Start `beam_train.py` in its own folder: Beam uploads the folder it is started from.
- The run stops after three hours at the latest. `beam machine list` shows which GPUs are free; the type is
  set in `beam_train.py`.
- When you are done, `beam volume delete glyphshift-training` removes the uploaded data.

Other services work as well. `beam_train.py` only calls `train()` from `train.py`, which needs PyTorch, the two
CSV files and `model.py`.

### Read the result

`train.py` prints the accuracy and two kinds of errors. **Correct text taken for a wrong layout** matters
most: there the app would change a word that was right. Compare it with the model before, not only the accuracy.

### Convert it

```sh
python3 Tools/CoreMLTrainer/export.py --model data/model.pt --output data/LayoutClassifier.mlmodel
```

This needs a Mac. It checks that the converted model gives the same answers and says whether the app expects
the same letters and classes. If not, change `alphabet` and `classLabels` in
`RightLayout/Sources/Core/CoreMLLayoutClassifier.swift` and add the new combinations to `LanguageHypothesis`.
Then copy the file to `RightLayout/Sources/Resources/`.

## 4. Check it in the app

```sh
swift test
```

With all the files in place, the tests that need them are no longer skipped. Run the checks of
[step 3 of the language guide](adding-a-language.md#step-3-check-it) too.

## 5. Open a pull request

Include:

- the source, the snapshot and the licence of the text: the `.source.json` file has them;
- the commands you ran;
- the numbers `train.py` printed, and the results of the checks before and after.

Leave out the text itself and the CSV files. If a licence asks for attribution, add it to `NOTICE`. Until the
licence of a source is clear, the model files stay out of the repository and only the scripts go in.
