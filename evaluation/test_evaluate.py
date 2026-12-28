import unittest
from dataclasses import replace
from math import exp

from evaluate import (Entry, FIELDS, choose_threshold, dataset, export_model, features, measure,
                      split_matters, unique_entries)
from sklearn.linear_model import LogisticRegression
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import StandardScaler


class SyntheticChecks(unittest.TestCase):
    def test_splits_are_by_matter(self):
        tr, val, test = map(set, split_matters())
        self.assertFalse(tr & val or tr & test or val & test)
        self.assertEqual(len(tr | val | test), 160)

    def test_ignore_identifiers_and_strip_retries(self):
        a = Entry(1, 2, 3, 640, 15, "Client call")
        b = replace(a, operation=1234, matter=111, staff=0)
        self.assertEqual(features(a, b), [0, 1, 1, 0])
        self.assertEqual(unique_entries([a, a, b]), [a, b])
        with self.assertRaises(ValueError):
            unique_entries([a, replace(a, length=20)])

    def test_candidate_loss_stays_in_recall(self):
        data = dataset([1, 2, 3, 4, 5], 2387)
        result = measure(data, data["y"])
        self.assertGreater(len(data["missed"]), 0)
        self.assertEqual(result["missed"], len(data["missed"]))
        self.assertLess(result["recall"], 1)
        for a, b in data["pairs"]:
            self.assertEqual((a.staff, a.matter), (b.staff, b.matter))

    def test_exported_weights_reproduce_the_estimator(self):
        d = dataset([5, 12, 18, 20], 213)
        model = make_pipeline(StandardScaler(), LogisticRegression()).fit(d["x"], d["y"])
        coefficients = export_model(model)
        scores = model.predict_proba(d["x"])[:, 1]
        for row, expected in zip(d["x"], scores):
            logit = coefficients["intercept"] + sum(coefficients["weights"][k] * x for k, x in zip(FIELDS, row))
            self.assertAlmostEqual(1 / (1 + exp(-logit)), expected)
        threshold = choose_threshold(d, scores)
        self.assertLessEqual(measure(d, [p >= threshold for p in scores])["false_per_100"], 0.5)
