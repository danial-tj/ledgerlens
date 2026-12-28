# Finding duplicates after edits

Can a model catch a shifted call without sending a reviewer too many false alarms? On **15,466 synthetic entries from 256 unseen matters**, the updated logistic regression found **189 more duplicate pairs** and raised **26 fewer false alerts** than the original model. Both models saw the same generated work. No Clio data entered training or testing.

[Compare a pair in Model lab](http://127.0.0.1:3100/lab) · [Validation and weights](scorer.json) · [Test counts, uncertainty and errors](comparison.json) · [First experiment](results.json)

![Duplicate scoring and workload on synthetic matters](../docs/model-lab.png)

## Final comparison on fresh matters

| Method | Found | Missed | False alerts | Precision | End-to-end recall | False alerts / 100 entries |
|---|---:|---:|---:|---:|---:|---:|
| Exact start and end | 667 | 804 | 48 | 93.29% | 45.34% | 0.310 |
| Original model, 15 min at 0.73 | 1,150 | 321 | 67 | 94.49% | 78.18% | 0.433 |
| Updated model, 30 min at 0.75 | **1,339** | **132** | **41** | **97.03%** | **91.03%** | **0.265** |
| All exact or updated flags | 1,339 | 132 | 86 | 93.96% | 91.03% | 0.556 |

The standalone model met the 0.50 target. Keeping every exact match and adding every model flag would produce 45 more false alerts than the standalone model. That combined policy exceeded the target. The product keeps mandatory exact reviews. **Find similar entries** lets a reviewer request a separate scan when the exact queue is clear. Scanning changes no totals, reserves no entries and never blocks an invoice. The combined row describes potential workload if every pair were surfaced, before filtering decided and reserved entries. Actual usage is unmeasured.

Resampling whole matters 2,000 times gave the updated model 95% percentile intervals of 96.15–97.90% precision, 89.54–92.36% recall and 0.187–0.343 false alerts per 100 entries. These intervals measure variation within the generator. Real firms may use different language, rounding and overlapping work patterns.

## How the experiment was kept separate

The [generator](evaluate.py) creates repeated operations, independent calls, legitimate work by different timekeepers, shortened descriptions and copies with shifted times or durations. Labels remain in a separate operation-to-session map. We split by matter before pairing, drop retries and restrict candidates to the same matter and timekeeper. A missed candidate counts against recall. Precision is the share of flagged pairs that are duplicates. False alerts per 100 use the number of unique entries as the denominator.

| Split for the selected window | Matters | Entries | Retries removed | Positive candidates | Negative candidates | Missed before scoring |
|---|---:|---:|---:|---:|---:|---:|
| Training | 96 | 5,845 | 439 | 606 | 1,540 | 0 |
| Validation | 160 | 9,569 | 694 | 936 | 2,484 | 0 |
| Test | 256 | 15,466 | 1,071 | 1,471 | 4,022 | 0 |

1. The [original benchmark](results.json) used 96 training, 32 validation and 32 test matters. Its test results of 47.5% exact recall and 76.5% model recall on 1,909 entries remain historical. We reused only those 96 training matters. Each new split has its own IDs and random stream.
2. We fitted standardization and logistic regression on training pairs. The original features were duration difference, interval intersection over union, Jaccard word similarity and absolute start delay. The extension adds relative duration difference, a back-to-back indicator and the share of the smaller normalized term set that appears in both notes. The [dictionary](scorer.json) expands shorthand and removes a few filler words. No identity or generator fields enter the estimator.
3. On 160 new validation matters, exact matches alone produced 0.523 false alerts per 100 entries. We evaluated the model independently, leaving 0.10 headroom below the 0.50 target. We searched thresholds from 0.01 to 1.00 in 0.01 steps for highest end-to-end recall at or below 0.40, breaking ties by precision and then the higher threshold. Across configurations we preferred recall, precision, a narrower window and fewer features, in that order.
4. We froze the winner in [scorer.json](scorer.json) before generating the 256 fresh test matters. [experiment.py](experiment.py) applies the frozen choices to the same held-out entries, including 1,471 true pairs. The original model still skips starts more than 15 minutes apart. The new model qualifies for optional review only if it improves recall, preserves or improves precision and stays within 0.50 false alerts per 100 entries.

### Validation choices

| Features | Window | Threshold | Duplicates found / 936 | Precision | Recall | False alerts / 100 |
|---|---:|---:|---:|---:|---:|---:|
| Original | 15 min | 0.83 | 679 | 96.45% | 72.54% | 0.261 |
| Original | 30 min | 0.83 | 664 | 96.23% | 70.94% | 0.272 |
| Extended | 15 min | 0.49 | 845 | 95.70% | 90.28% | 0.397 |
| Extended | 30 min | 0.75 | 846 | 95.70% | 90.38% | 0.397 |

The longer window let 57 previously missed validation pairs reach scoring. With the added features it found only one more true pair than the 15-minute version at the same alert count. Most of the improvement came from the features. The new weights include a negative raw word-similarity coefficient alongside positive normalized containment. The generator often edits copies and repeats wording on legitimate follow-ups, so the model can reward abbreviations too strongly.

## Failure cases

- A ten-minute lease draft copied at the exact moment the first ended looked like legitimate consecutive work. V2 missed it.
- Two independent one-hour lease drafts started ten minutes apart with the same note. V2 flagged them. A reviewer can keep both.
- The longest generated shift is 30 minutes. Zero missed candidates at that window reflects the generator. A real duplicate outside the window would never reach the model.

## Explaining an individual score

In **Model lab** or a suggested pair, open **What influenced this score?** The seven bars show each feature value multiplied by its fitted coefficient. Both directions use the same scale within a pair. Add these terms to the intercept and apply the logistic function. That gives the displayed score. The bars use a zero input as the reference and show differences in log-odds. Their sizes depend on feature encoding, and correlated inputs can move together.

For the default three-minute shift, normalized word coverage adds 10.48 and time overlap adds 2.32. Raw word similarity subtracts 3.92 and the start delay subtracts 0.10. Adding the intercept of −4.23 gives approximately 4.55, a score of 0.990. The browser updates the breakdown as the example changes and hides it outside the candidate window. Rails computes the actual paired entries independently.

[See the live calculation](../docs/explanation.png)

## Reviewer feedback

1. Confirm a model suggestion as a reviewer. Optionally select **Same work recorded twice** or **Two different activities** in the confirmation dialog. Skipping leaves the example out of the export. The billing decision and the label are independent.
2. Open **Model lab → Reviewer feedback**. Counts include only completed model reviews in the current workspace that captured feature evidence. The server stores the verified score, version, threshold, inputs and optional label together with the review. Retries reuse a single review. Exact reviews and older decisions without evidence remain outside this dataset.
3. Choose **Download labelled pairs**. Keep one snapshot in a private location. The matter group number is local to that snapshot. Do not concatenate overlapping downloads. Features can describe timing patterns even though the file omits names, record IDs, free text and amounts.
4. Run `python3 evaluation/feedback.py /path/to/ledgerlens-feedback.json` with the evaluation environment activated. This checks input fields and reconstructs every score before fitting a temporary candidate with the original synthetic training matters plus the labels. Both models use the same 0.75 threshold on the original 160 synthetic validation matters. Nothing writes to the frozen model, held-out results or ledger.

### Why the candidate stays offline

Reviewers only see selected suggestions and can skip labels. Their choices cannot estimate recall on all entries. A smoke test labelled the two fictional Cedar Lane meetings as separate work. The refit reduced false alerts from 38 to 37 on validation, but also found seven fewer true pairs (839 versus 846). This one-label exercise verifies the data path. It gives no evidence of improved accuracy. A replacement model would need independently labelled samples including unflagged work and a fresh matter-level holdout.

## Reproduce locally

Run from the Rails directory with Python 3.12 and the pinned dependencies.

```sh
python3 -m pip install -r evaluation/requirements.txt
python3 -m unittest discover -s evaluation
python3 evaluation/experiment.py select
python3 evaluation/experiment.py test
```

`select` uses training and validation only. `test` reads the frozen export and [original model](results.json) and writes [comparison.json](comparison.json). Replaying this split verifies reproducibility. For future model selection, reserve a different test set. The historical command `python3 evaluation/evaluate.py` reproduces V1. Restart Rails to load changed exports.

The [Ruby scorer](../app/services/duplicate_suggestions.rb) rechecks candidates under a matter lock before a decision. The [browser calculator](../app/assets/javascripts/lab.js) uses the same exported coefficients. Tests check a shifted example in all three implementations.
