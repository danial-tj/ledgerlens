from copy import deepcopy
import json
import unittest
from unittest.mock import patch

from evaluate import Entry, dataset
from experiment import ARTIFACT, EXTENDED, TRAIN, VALID, extended, score
from feedback import check_snapshot, compare_feedback


class FeedbackChecks(unittest.TestCase):
    def setUp(self):
        self.rule = json.loads(ARTIFACT.read_text())
        a = Entry(1, 2, 3, 540, 15, "Client call")
        b = Entry(2, 2, 3, 543, 15, "Call w client")
        x = extended(a, b)
        self.row = {"group": 1, "label": "distinct", "version": self.rule["version"],
                    "threshold": self.rule["threshold"], "score": score(self.rule["model"], x),
                    "features": dict(zip(EXTENDED, x, strict=True))}
        self.data = {"schema": 1, "source": "reviewed_suggestions", "rows": [self.row]}

    def test_candidate_uses_training_and_validation_without_changing_the_model(self):
        before = ARTIFACT.read_bytes()
        with patch("feedback.dataset", wraps=dataset) as generate:
            result = compare_feedback(self.data)
        self.assertEqual([call.args[0] for call in generate.call_args_list], [TRAIN, VALID])
        self.assertEqual(result["labels"], {"distinct": 1})
        self.assertEqual(result["feedback_matter_count"], 1)
        self.assertEqual(result["synthetic_validation_matters"], 160)
        self.assertIn("false_per_100", result["candidate"])
        self.assertEqual(before, ARTIFACT.read_bytes())

    def test_rejects_raw_text_version_mismatches_and_invalid_scores(self):
        for change in [{"note": "private"}, {"version": 1}, {"score": 0.8}, {"label": "exclude"},
                       {"label": None}, {"threshold": 0}, {"group": "Example client"}]:
            with self.subTest(change=change), self.assertRaises(ValueError):
                check_snapshot({**self.data, "rows": [{**self.row, **change}]}, self.rule)
        with self.assertRaises(ValueError):
            check_snapshot({**self.data, "rows": []}, self.rule)

    def test_rejects_bad_features_and_extra_metadata(self):
        for change in [{"client_id": 30}, {"start_gap": 31}, {"overlap": -1},
                       {"duration_gap": float("nan")}, {"adjacent": True}]:
            data = deepcopy(self.data)
            data["rows"][0]["features"].update(change)
            with self.subTest(change=change), self.assertRaises(ValueError):
                check_snapshot(data, self.rule)
