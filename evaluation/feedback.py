"""Compare a local reviewer-informed candidate on synthetic validation matters only."""
import argparse
from collections import Counter
import json
import math
from pathlib import Path

from sklearn.linear_model import LogisticRegression
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import StandardScaler

from evaluate import SEED, dataset, export_model, measure
from experiment import ARTIFACT, EXTENDED, TRAIN, VALID, VALID_SEED, extended, score


def numeric(value):
    return type(value) in (float, int) and math.isfinite(value)


def check_snapshot(data, rule):
    if (not isinstance(data, dict) or set(data) != {"source", "schema", "rows"}
            or data["source"] != "reviewed_suggestions" or data["schema"] != 1
            or not isinstance(data["rows"], list) or not data["rows"]):
        raise ValueError("Use one nonempty LedgerLens feedback download.")
    fields = {"group", "label", "features", "version", "score", "threshold"}
    for index, row in enumerate(data["rows"], 1):
        error = ValueError(f"Row {index} is incompatible with the frozen scorer.")
        if (not isinstance(row, dict) or set(row) != fields or type(row["group"]) is not int
                or row["group"] < 1 or row["label"] not in ("duplicate", "distinct")
                or row["version"] != rule["version"] or row["threshold"] != rule["threshold"]):
            raise error
        x = row["features"]
        if (not isinstance(x, dict) or set(x) != set(EXTENDED)
                or not all(numeric(v) and v >= 0 for v in x.values())
                or x["adjacent"] not in (0, 1) or x["start_gap"] > rule["window_minutes"]
                or x["start_gap"] == x["duration_gap"] == 0
                or any(x[k] > 1 for k in ("overlap", "containment", "note_similarity", "relative_duration_gap"))
                or not numeric(row["score"]) or row["score"] < rule["threshold"]
                or not math.isclose(score(rule["model"], [x[k] for k in EXTENDED]), row["score"], abs_tol=1e-9)):
            raise error
    return data["rows"]


def compare_feedback(snapshot):
    rule = json.loads(ARTIFACT.read_text())
    rows = check_snapshot(snapshot, rule)
    # Inputs from one matter stay together on the training side. No review labels
    # are used to validate the model or to alter the original benchmark.
    train = dataset(TRAIN, SEED + 1, rule["window_minutes"], extended)
    valid = dataset(VALID, VALID_SEED, rule["window_minutes"], extended)
    model = make_pipeline(StandardScaler(), LogisticRegression(max_iter=500, random_state=SEED))
    model.fit(train["x"] + [[r["features"][k] for k in EXTENDED] for r in rows],
              train["y"] + [int(r["label"] == "duplicate") for r in rows])

    def metrics(weights):
        return measure(valid, [score(weights, row) >= rule["threshold"] for row in valid["x"]])

    return {
        "labels": dict(Counter(r["label"] for r in rows)),
        "feedback_matter_count": len({r["group"] for r in rows}),
        "synthetic_validation_matters": len(VALID),
        "fixed_threshold": rule["threshold"],
        "frozen": metrics(rule["model"]),
        "candidate": metrics(export_model(model, EXTENDED)),
        "scope": "Exploratory validation only. Labels cover selected suggestions. The deployed scorer is unchanged.",
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("snapshot", type=Path)
    args = parser.parse_args()
    try:
        report = compare_feedback(json.loads(args.snapshot.read_text()))
    except (OSError, ValueError, OverflowError) as error:
        parser.error(str(error))
    print(json.dumps(report, indent=2))
