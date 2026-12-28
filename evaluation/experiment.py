"""Select on development data, freeze a scorer, then measure it on untouched matters."""
import argparse
from collections import Counter
import json
from math import exp
from pathlib import Path
import re

import numpy as np
from sklearn.linear_model import LogisticRegression
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import StandardScaler

from evaluate import (FIELDS, MAX_FALSE_PER_100, SEED, dataset, explain, export_model, features,
                      measure, split_matters)

ROOT = Path(__file__).parent
ARTIFACT = ROOT / "scorer.json"
REPORT = ROOT / "comparison.json"
TRAIN = split_matters()[0]  # Same 96 training matters as the first benchmark.
VALID = range(160, 320)
HELD = range(320, 576)
VALID_SEED, TEST_SEED = 18201, 18202
WINDOWS = (15, 30)
SELECTION_CAP = 0.40  # Leave headroom below 0.50 for sampling variation.
EXTENDED = FIELDS + ("containment", "adjacent", "relative_duration_gap")
# Small, inspectable legal shorthand dictionary. No session or record identifiers.
TERMS = {"agmt": "agreement", "prep": "prepare", "appt": "appointment", "mtg": "meeting",
         "docs": "documents", "oc": "opposing counsel", "w": "", "with": "", "to": "", "for": "", "the": ""}


def terms(text):
    return {word for t in re.findall("[a-z0-9]+", text.lower()) for word in TERMS.get(t, t).split()}


def extended(a, b):
    left, right = terms(a.note), terms(b.note)
    containment = len(left & right) / max(1, min(len(left), len(right)))
    adjacent = int(a.start + a.length == b.start or b.start + b.length == a.start)
    return features(a, b) + [containment, adjacent, abs(a.length - b.length) / max(a.length, b.length)]


def exact(row):
    return row[0] == row[3] == 0


def score(model, row):
    logit = model["intercept"] + sum(model["weights"][name] * value for name, value
                                     in zip(EXTENDED, row) if name in model["weights"])
    return 1 / (1 + exp(-max(-700, min(700, logit))))


def choose(data, scores):
    # Select the standalone scorer. Never suppress an existing exact review on the desk.
    options = []
    for i in range(1, 101):
        cutoff = i / 100
        flags = [p >= cutoff for p in scores]
        metrics = measure(data, flags)
        if metrics["false_per_100"] <= SELECTION_CAP:
            options.append((metrics["recall"], metrics["precision"], cutoff, metrics))
    if not options:
        raise ValueError("No threshold meets the selection cap.")
    return max(options)[2:]


def select():
    trials = []
    for window in WINDOWS:
        for name, extract, fields in [("original", features, FIELDS), ("extended", extended, EXTENDED)]:
            train = dataset(TRAIN, SEED + 1, window, extract)
            valid = dataset(VALID, VALID_SEED, window, extract)
            model = make_pipeline(StandardScaler(), LogisticRegression(max_iter=500, random_state=SEED))
            model.fit(train["x"], train["y"])
            coefficients = export_model(model, fields)
            scores = [score(coefficients, row) for row in valid["x"]]
            cutoff, metrics = choose(valid, scores)
            exact_flags = [exact(row) for row in valid["x"]]
            combined = [f or p >= cutoff for f, p in zip(exact_flags, scores, strict=True)]
            trials.append(dict(features=name, window_minutes=window, threshold=cutoff, metrics=metrics,
                               exact=measure(valid, exact_flags), assisted=measure(valid, combined),
                               train=train["counts"], validation=valid["counts"], model=coefficients))
    best = max(trials, key=lambda t: (t["metrics"]["recall"], t["metrics"]["precision"],
                                      -t["window_minutes"], -len(t["model"]["weights"])))
    return {"synthetic": True, "version": 2, "features": best["features"], "terms": TERMS,
            "selection_cap": SELECTION_CAP, "budget": MAX_FALSE_PER_100, "threshold": best["threshold"],
            "window_minutes": best["window_minutes"], "model": best["model"],
            "candidates": [{k: v for k, v in t.items() if k != "model"} for t in trials]}


def bootstrap(data, flags):
    """Resample whole matters, keeping related pairs together."""
    groups = Counter(e.matter for e in data["records"])
    truth = Counter(a.matter for (a, _), y in zip(data["pairs"], data["y"]) if y)
    truth.update(a.matter for a, _ in data["missed"])
    tp, fp = Counter(), Counter()
    for (a, _), y, flag in zip(data["pairs"], data["y"], flags, strict=True):
        if flag:
            (tp if y else fp)[a.matter] += 1
    table = np.array([[groups[m], truth[m], tp[m], fp[m]] for m in sorted(groups)])
    ids = np.random.default_rng(39).integers(len(table), size=(2000, len(table)))
    entries, positives, hits, noise = table[ids].sum(axis=1).T
    ratios = {"recall": hits / positives, "precision": hits / (hits + noise), "false_per_100": 100 * noise / entries}
    return {name: np.quantile(values, [0.025, 0.975]).tolist() for name, values in ratios.items()}


def compare(artifact):
    original = json.loads((ROOT / "results.json").read_text())
    data = dataset(HELD, TEST_SEED, artifact["window_minutes"], extended)
    base = [exact(row) for row in data["x"]]
    previous = [row[3] <= original["window_minutes"] and score(original["model"], row) >= original["threshold"]
                for row in data["x"]]
    proposed = [score(artifact["model"], row) >= artifact["threshold"] for row in data["x"]]
    assisted = [a or b for a, b in zip(base, proposed, strict=True)]
    methods = {"exact": base, "previous": previous, "model": proposed, "assisted": assisted}
    results = {k: {**measure(data, v), "intervals": bootstrap(data, v)} for k, v in methods.items()}
    misses = [explain(a, b, "Below the score threshold") for (a, b), y, flag in
              zip(data["pairs"], data["y"], proposed) if y and not flag]
    outside = [explain(a, b, "Outside the candidate window") for a, b in data["missed"]]
    false = [explain(a, b, "Separate sessions flagged by the model") for (a, b), y, flag, rule in
             zip(data["pairs"], data["y"], proposed, base) if not y and flag and not rule]
    return dict(synthetic=True, version=artifact["version"], seed=TEST_SEED, test=data["counts"],
                methods=results, misses=misses[:1] + outside[:1] if outside else misses[:2],
                false_examples=false[:1],
                advisory_eligible=bool(results["model"]["false_per_100"] <= artifact["budget"]
                                       and results["model"]["recall"] > results["previous"]["recall"]
                                       and results["model"]["precision"] >= results["previous"]["precision"]))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=("select", "test"))
    stage = parser.parse_args().stage
    if stage == "select":
        output, result = ARTIFACT, select()
    else:
        output, result = REPORT, compare(json.loads(ARTIFACT.read_text()))
    output.write_text(json.dumps(result, indent=2, allow_nan=False) + "\n")
    print(output.name)
    for row in result.get("candidates", []):
        print(row["features"], row["window_minutes"], row["threshold"], row["metrics"])
    for name, metrics in result.get("methods", {}).items():
        print(name, {k: v for k, v in metrics.items() if k != "intervals"})
