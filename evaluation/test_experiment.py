from dataclasses import replace
from itertools import combinations
import json
import unittest

from sklearn.linear_model import LogisticRegression
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import StandardScaler

from evaluate import Entry, dataset, export_model, measure, split_matters
from experiment import (ARTIFACT, EXTENDED, TRAIN, VALID, HELD, SELECTION_CAP, choose, extended, score,
                        select)


class ScorerChecks(unittest.TestCase):
    def test_no_matter_from_the_first_experiment_in_either_new_split(self):
        original = set().union(*split_matters())
        for left, right in combinations([original, set(VALID), set(HELD)], 2):
            self.assertFalse(left & right)
        self.assertEqual(TRAIN, split_matters()[0])

    def test_terms_timing_symmetry_and_ignored_identifiers(self):
        a = Entry(15, 3, 4, 540, 15, "Call with client")
        b = replace(a, operation=1287, matter=0, staff=2, start=555, note="Client call")
        self.assertEqual(extended(a, b), extended(b, a))
        self.assertEqual(extended(a, b), [0, 0, 2/3, 15, 1, 1, 0])
        self.assertEqual(extended(a, replace(a, note="..."))[4], 0)
        self.assertEqual(extended(a, replace(a, matter=7, staff=15)), extended(a, a))

    def test_window_comparison_keeps_the_same_people_and_ground_truth(self):
        short, long = (dataset(range(12), 101, window, extended) for window in (15, 30))
        self.assertEqual(short["records"], long["records"])
        self.assertEqual(short["counts"]["positive_pairs"], long["counts"]["positive_pairs"])
        self.assertTrue(short["missed"])
        self.assertLess(len(long["missed"]), len(short["missed"]))

    def test_threshold_and_portable_coefficients(self):
        data = dataset(range(12), 491, 30, extended)
        model = make_pipeline(StandardScaler(), LogisticRegression()).fit(data["x"], data["y"])
        exported = export_model(model, EXTENDED)
        scores = [score(exported, row) for row in data["x"]]
        for p, ref in zip(scores, model.predict_proba(data["x"])[:, 1], strict=True):
            self.assertAlmostEqual(p, ref, places=12)
        cutoff, result = choose(data, scores)
        self.assertEqual(measure(data, [p >= cutoff for p in scores]), result)
        self.assertLessEqual(result["false_per_100"], SELECTION_CAP)

    def test_frozen_choice_is_reproducible_without_test_data(self):
        frozen = json.loads(ARTIFACT.read_text())
        call = Entry(1, 2, 3, 540, 15, "Client call")
        copy = replace(call, operation=2, start=543, note="Call w client")
        # Also exercised by the Rails scorer and browser lab.
        self.assertAlmostEqual(score(frozen["model"], extended(call, copy)), 0.9895882781616341)
        current = select()
        for field in ["features", "threshold", "window_minutes", "terms", "candidates"]:
            self.assertEqual(current[field], frozen[field])
        for key, value in current["model"]["weights"].items():
            self.assertAlmostEqual(value, frozen["model"]["weights"][key], places=6)
