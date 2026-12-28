"""Reproduce the synthetic duplicate detection benchmark. No client data or network."""
from collections import Counter, defaultdict
from dataclasses import dataclass
from itertools import combinations
import json
from pathlib import Path
from random import Random
import re

from sklearn.linear_model import LogisticRegression
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import StandardScaler

SEED = 4217
WINDOW = 15
MAX_FALSE_PER_100 = 0.5
FIELDS = ("duration_gap", "overlap", "note_similarity", "start_gap")
NOTES = [
    ("Client call", "Call w client"), ("Draft lease agreement", "Lease draft"),
    ("Review contract", "Review agmt"), ("Prepare for hearing", "Hearing prep"),
    ("Email to opposing counsel", "Email OC"), ("Revise application", "Revise app"),
    ("Research case law", "Case research"), ("Review exhibits", "Review docs")
]


@dataclass(frozen=True)
class Entry:
    operation: int
    matter: int
    staff: int
    start: int   # Minutes from the start of the synthetic week
    length: int
    note: str


def generate(matter_ids, rnd):
    """Return operations and a separate mapping to underlying sessions."""
    operations, truth = [], {}

    def add(matter, staff, start, length, note, copied_from=None):
        op = len(truth)
        truth[op] = op if copied_from is None else copied_from
        entry = Entry(op, matter, staff, start, length, note)
        operations.append(entry)
        if rnd.random() < 0.07:
            operations.append(entry)  # Re-sent after the acknowledgement was lost.
        return op

    for matter in matter_ids:
        for day in range(6):
            for _ in range(rnd.randint(5, 9)):
                start = 1440 * day + rnd.randrange(510, 990, 5)
                staff = rnd.randrange(3)
                length = rnd.choice((10, 15, 15, 20, 30, 45, 60))
                note, edited = rnd.choice(NOTES)
                original = add(matter, staff, start, length, note)
                if rnd.random() < 0.14:
                    shift = rnd.choices([0, 1, 2, 3, 5, 10, 20, 30], [45, 10, 10, 9, 12, 7, 5, 2])[0]
                    change = rnd.choice((0, 0, 0, 0, 1, -2, 5)) if shift else 0
                    revised = rnd.choice((note, edited, edited, note + " follow up"))
                    add(matter, staff, start + shift * rnd.choice((-1, 1)), length + change, revised, original)
                # Legitimate close calls, parallel work by colleagues and back-to-back blocks.
                if rnd.random() < 0.13:
                    add(matter, staff, start + rnd.choice((length, 60, 120)), length, note)
                if rnd.random() < 0.12:
                    add(matter, (staff + 1) % 3, start, length, note)
                if rnd.random() < 0.05:
                    other_note = rnd.choice([n for n, _ in NOTES if n != note])
                    add(matter, staff, start + rnd.choice((0, 2, 5, 12)), rnd.choice((10, 15, 30)), other_note)
    return operations, truth


def unique_entries(operations):
    records = {}
    for entry in operations:
        previous = records.setdefault((entry.staff, entry.operation), entry)
        if previous != entry:
            raise ValueError("Conflicting operation in synthetic data")
    return list(records.values())


def features(a, b):
    def terms(note):
        return set(re.findall("[a-z0-9]+", note.lower()))

    left, right = terms(a.note), terms(b.note)
    intersection = max(0, min(a.start + a.length, b.start + b.length) - max(a.start, b.start))
    return [abs(a.length - b.length), intersection / (a.length + b.length - intersection),
            len(left & right) / max(1, len(left | right)), abs(a.start - b.start)]


def split_matters():
    ids = list(range(160))
    Random(SEED).shuffle(ids)
    return ids[:96], ids[96:128], ids[128:]


def dataset(ids, seed, window=WINDOW, extract=features):
    operations, truth = generate(ids, Random(seed))
    records = unique_entries(operations)
    sessions = defaultdict(list)
    groups = defaultdict(list)
    for entry in records:
        sessions[truth[entry.operation]].append(entry)
        groups[(entry.matter, entry.staff)].append(entry)

    duplicates = [pair for session in sessions.values() for pair in combinations(session, 2)]
    missed = [(a, b) for a, b in duplicates if a.matter != b.matter or a.staff != b.staff
              or abs(a.start - b.start) > window]
    pairs = []
    for group in groups.values():
        group.sort(key=lambda e: e.start)
        for i, a in enumerate(group):
            for b in group[i + 1:]:
                if b.start - a.start > window:
                    break
                pairs.append((a, b))

    x = [extract(a, b) for a, b in pairs]
    y = [int(truth[a.operation] == truth[b.operation]) for a, b in pairs]
    assert sum(y) + len(missed) == len(duplicates)
    counts = {
        "matters": len(ids), "entries": len(records), "retries_removed": len(operations) - len(records),
        "positive_pairs": len(duplicates), "candidate_positive": sum(y), "candidate_negative": len(y) - sum(y),
        "missed_by_window": len(missed)
    }
    return dict(counts=counts, pairs=pairs, missed=missed, x=x, y=y, records=records)


def measure(data, flags):
    counts = data["counts"]
    matrix = Counter(zip(data["y"], flags, strict=True))
    tp, fp = matrix[1, True], matrix[0, True]
    return {
        "true_positives": tp, "false_positives": fp, "missed": counts["positive_pairs"] - tp,
        "precision": tp / max(tp + fp, 1), "recall": tp / counts["positive_pairs"],
        "false_per_100": 100 * fp / counts["entries"]
    }


def choose_threshold(data, scores):
    # Choose on validation matters only. The budget is fixed before evaluating the test set.
    choices = []
    for i in range(1, 101):
        threshold = i / 100
        result = measure(data, [score >= threshold for score in scores])
        if result["false_per_100"] <= MAX_FALSE_PER_100:
            choices.append((result["recall"], result["precision"], threshold))
    return max(choices)[2]


def export_model(model, fields=FIELDS):
    scaler, classifier = model.steps[0][1], model.steps[1][1]
    weights = classifier.coef_[0] / scaler.scale_
    bias = classifier.intercept_[0] - weights @ scaler.mean_
    return {"weights": dict(zip(fields, weights.tolist(), strict=True)), "intercept": float(bias)}


def explain(a, b, why):
    def display(entry):
        minute = entry.start % 1440
        return {"time": f"{minute // 60:02d}:{minute % 60:02d}", "minutes": entry.length, "note": entry.note}
    return {"a": display(a), "b": display(b), "why": why}


def evaluate():
    train_ids, valid_ids, held_ids = split_matters()
    train = dataset(train_ids, SEED + 1)
    valid = dataset(valid_ids, SEED + 2)
    model = make_pipeline(StandardScaler(), LogisticRegression(max_iter=500, random_state=SEED))
    model.fit(train["x"], train["y"])
    threshold = choose_threshold(valid, model.predict_proba(valid["x"])[:, 1])

    held = dataset(held_ids, SEED + 3)
    scores = model.predict_proba(held["x"])[:, 1]
    flags = [p >= threshold for p in scores]
    exact = [x[0] == 0 and x[3] == 0 for x in held["x"]]
    missed = [explain(*pair, "Below the model threshold") for pair, y, predicted
              in zip(held["pairs"], held["y"], flags) if y and not predicted]
    outside = [explain(*pair, "Outside the candidate window") for pair in held["missed"]]
    report = {
        "synthetic": True, "seed": SEED, "window_minutes": WINDOW, "threshold": threshold,
        "validation_budget": MAX_FALSE_PER_100, "model": export_model(model),
        "splits": {k: v["counts"] for k, v in zip(["train", "validation", "test"], [train, valid, held])},
        "exact": measure(held, exact), "logistic": measure(held, flags), "misses": (missed[:1] + outside[:1])
    }
    return report


if __name__ == "__main__":
    result = evaluate()
    output = json.dumps(result, indent=2, allow_nan=False)
    Path(__file__).with_name("results.json").write_text(output + "\n")
    print(output)
