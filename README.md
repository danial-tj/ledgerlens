# <img src="app/assets/images/mark.svg" width="32" alt=""> LedgerLens

A timekeeper saves a client call and loses the response. Retrying with the same recording ID returns the saved entry. When two different recordings look like the same work, LedgerLens shows both charges and lets a reviewer decide what belongs on the invoice.

[One-page brief](docs/ledgerlens-brief.pdf) · [Browser demo · 77 s](docs/ledgerlens-demo.mp4) · [iOS recovery · 80 s](docs/ios-recovery.mp4) · [Model evaluation](evaluation/README.md) · [Test output](docs/test-output.txt)

![A fictional CAD 135 draft with a possible duplicate and a preview of the CAD 90 total](docs/review-desk.png)

| What was tested | Result | Code |
| --- | --- | --- |
| Edited notes and shifted times | The updated model reached **97.03% precision and 91.03% recall** on 15,466 synthetic entries across 256 unseen matters. Reviewers choose when to scan. | [Experiment](evaluation/experiment.py) · [Rails scorer](app/services/duplicate_suggestions.rb) |
| A lost reply after a server commit | A force-quit, simulated outage and two reconnects in iOS Simulator left **one entry, one creation event and CAD 1.05**. | [SQLite queue](mobile/src/ledger.ts) · [Rails transaction](app/services/record_time.rb) |
| Three imports from a Canadian Clio Manage trial | Two fictional activities totalled **65 minutes**. Missing start times kept both outside the draft. | [Clio setup and limits](docs/clio.md) |

LedgerLens is an independent local portfolio project. The identity menu is for development. Keep the app on loopback and use fictional data only. The main demo, model and sample imports work without an external account, API key or AI service.

[Architecture](#how-the-ledger-stays-consistent) · [Design](docs/design.md) · [iOS setup](mobile/README.md) · [Search measurements](docs/search.md) · [Sample invoice](docs/invoice-example.pdf)

## Start a fresh checkout

From the directory containing `compose.yaml`, use Docker with Compose.

```sh
cp .env.example .env
docker compose up --build -d --wait
docker compose ps
```

Open [the review desk](http://127.0.0.1:3100). Change `APP_PORT` in `.env` if 3100 is occupied. Compose waits for MySQL and Redis, prepares the database, seeds it and starts Rails and a Sidekiq worker. The database and queue have named volumes. Only Rails publishes a host port. Run `docker compose down` to stop the stack while preserving the volumes.

### Run on the original development Mac

The private environment in this working folder already contains Ruby, MySQL, Redis, Python, browser tools and npm. It is excluded from Git and the source archive. From the project folder, start the app and worker with the following command when they are stopped.

```sh
bin/dev
```

On this Mac, MySQL and Redis use local sockets with TCP disabled. Ctrl+C stops Rails and the worker in a foreground terminal. The private databases remain running. To stop them after the app exits, run these commands in a subshell.

```sh
(
  source .local/env.sh
  mysqladmin --no-defaults --socket="$DB_SOCKET" -u root shutdown
  "$base/redis/bin/redis-cli" -s "$base/redis.sock" shutdown
)
```

For another native installation, use Ruby 3.4.13 with Bundler 2.6.9, MySQL with client headers, Redis 8, Python 3.12 and Node 24. Set `DB_HOST`, `DB_USERNAME`, `DB_PASSWORD` and `REDIS_URL` for your local services. Grant access only to `ledgerlens_development`, `ledgerlens_test` and `ledgerlens_browser`. The MySQL user must be able to create tables and rebuild the test schema.

```sh
bundle install
python3 -m venv .venv
source .venv/bin/activate
python3 -m pip install -r script/requirements.txt -r test/system/requirements.txt -r evaluation/requirements.txt
python3 -m playwright install --only-shell chromium
bin/dev
```

## Try the model

1. As **Maya Patel** in Alder Legal, open [Model lab](http://127.0.0.1:3100/lab). Change the second recording’s delay, length or wording. The comparison runs in the browser.
2. Choose **Review sample pair** to open two fictional Cedar Lane entries. The second starts three minutes later. “Client meeting” and “Mtg w client” overlap for 12 minutes. The exact rule misses them.
3. Open **What influenced this score?** to see the seven signed feature contributions. Keeping both leaves CAD 90. Excluding one leaves CAD 45. Only a reviewer’s confirmed decision with a reason changes the ledger. Reopening the sample preserves that decision.
4. Optionally label the pair in the confirmation dialog. The label answers whether the entries represent the same work. Reviewers can keep both charges and still identify a duplicate. Model lab shows workspace totals and offers a [numeric export for offline experiments](evaluation/README.md#reviewer-feedback).

![Reviewer comparing two shifted recordings and the effect of excluding one](docs/suggestion.png)

**Why keep the scan optional?** The new logistic regression found 189 more duplicate pairs with 26 fewer false alerts than the original on the same synthetic test set. On its own it produced 0.265 false alerts per 100 entries. Surfacing every exact match and every model flag together would raise that to 0.556, above the 0.50 target. Exact reviews stay mandatory. Once they are resolved, a reviewer can select **Find similar entries**. A scan never changes the total or blocks an invoice. [See the holdout design, failure cases and uncertainty](evaluation/README.md).

## Run the six-step demo

For a quick look, open **Harbour Studio** and select **Load sample entries** if the draft is empty. Close the guided walkthrough first if it’s open. The striped bar follows the entry selected for exclusion. The preview shows the effect on the bill before a reviewer confirms. Press **⌘ K** on Mac or **Ctrl K** on Windows and Linux to find a matter or page. Press **?** for the other shortcuts.

The first launch opens Harbour Studio's Contract review with the third recording already flagged. Select **Run demo** and then **Start demo** to go back to an empty sample. The walkthrough switches between Alex Morgan, the timekeeper, and Maya Patel, the reviewer. It resets only the marked sample entries and associated review data. Manual entries remain in the matter and count toward its total. Frozen invoice snapshots remain available.

All three samples use the same note, one timekeeper and CAD 180/hour. The table assumes no additional entries. Times below are UTC on January 12, 2027. The browser converts them to local time.

| Action | Saved | Pending | Draft CAD |
| --- | ---: | ---: | ---: |
| Save A at 09:00 for 15 minutes and discard the acknowledgement | 1 | 0 | $45.00 |
| Resend the same UUID and body twice | 1 | 0 | $45.00 |
| Record B at 11:00 for 15 minutes | 2 | 0 | $90.00 |
| Record C at 09:00 with a different UUID | 3 | 1 | $135.00 |
| Switch to reviewer, select C, enter a reason and confirm exclusion | 3 | 0 | $90.00 |
| Refresh the page and replay C as the timekeeper | 3 | 0 | $90.00 |

**Keep both** also requires a reason and leaves the total at $135. The audit trail records one decision with the original and resulting totals. Select an entry letter to inspect its client UUID and captured rate.

## Explore the other workflows

- **Invoices** blocks new drafts while reviews are pending. Once clear, a reviewer can reserve unbilled lines and generate a PDF. Refresh to download it. Changing the memo creates a new document version. Opening two tabs and submitting competing edits shows both the saved and unsaved memos. The review desk continues to show all included time. Invoices list only unreserved time as available.
- **Billing history** searches the current workspace by entry note, matter, timekeeper, date and inclusion state. A result links to its original entry. The [10,000-entry comparison](docs/search.md) documents why MySQL handles these searches.
- **Imports** reads [three normalized fixtures](db/samples/activities.json) into Aster Works. Two timed activities create a review. A date-only record stays outside the draft. Reimporting preserves the original snapshot and human decision.
- **Clio Manage** appears under **Imports** for Maya Patel. With a [Canadian trial connection](docs/clio.md), choose **Sync Clio** to refresh the mapped matter. The summary counts only the latest live entries. The two local examples work without a Clio account.
- **iOS capture** provides Today, Pending and Draft screens. Local signed tokens expire after 24 hours. SQLite persists the UUID at timer start and stores the completed work and upload together. An HTTP 429 deadline survives restarts and applies to new uploads for the same account. Follow the [recovery steps](mobile/README.md) to simulate an outage and drop the next successful reply.

## How the ledger stays consistent

![Browser, iOS and Clio data paths through Rails, the matter lock, MySQL, optional scoring and invoice export](docs/architecture.svg)

The application serializes writes to one matter. Acquiring its row lock before any ordinary reads prevents a waiting InnoDB transaction from using an older snapshot. One busy matter can become a bottleneck. Different matters can proceed independently, and a separate unique index on workspace, timekeeper and UUID handles races across matters.

[RecordTime](app/services/record_time.rb) normalizes whole-second timestamps to UTC, compares the submitted fields on replay, and stores the entry, ordered review pairs and creation event in one transaction. A unique-key loser reloads the committed operation in the authorized workspace after rollback. [DecideReview](app/services/decide_review.rb) takes the same lock, excludes a line only after a reviewer confirms, closes affected pending pairs and writes a single decision event.

Line amounts use integer arithmetic. For positive durations the formula is `(hourly_rate_cents * seconds + 1800).div(3600)`. Round each line once and sum the lines. One second at $90/hour is 2.5 cents and rounds to **3 cents**. One second at $18/hour is 0.5 cent and rounds to **1 cent**. Both cases have regression tests.

[FreezeInvoice](app/services/freeze_invoice.rb) checks the reviewed ID set, reserves each entry once and persists an export request with a frozen snapshot. [InvoiceWorker](app/jobs/invoice_worker.rb) stores the PDF in MySQL under the unique invoice and version. A crash before acknowledgement reuses the stored bytes on retry. Pending jobs are re-enqueued on worker startup, from **Retry export**, or with `bin/rails invoices:recover`. PDFs in MySQL keep the demonstration self-contained. Large archives would need separate storage and retention controls.

## JSON interface

Browser writes require a session and Rails CSRF token. Mobile requests use a short-lived bearer token scoped to a seeded timekeeper. Browser cookies are ignored on bearer requests. Actors, workspaces and rates come from the server.

| Method and path | Behavior |
| --- | --- |
| `POST /api/v1/time_entries` | Supply a UUID in `client_entry_id`, a `matter_id`, ISO 8601 `started_at` and `ended_at` with explicit offsets, and a `note`. Returns 201 on creation, 200 with the current state on replay, 409 on changed payload. |
| `GET /api/v1/matters/:id/draft` | Returns entries, pending pairs, total cents, review exposure, currency, provisional flag and events in one snapshot. |
| `POST /api/v1/reviews/:id/decision` | Supply `decision` as `keep_both` or `exclude` and a nonempty `reason`. Exclusion also requires `target_entry_id`. Identical decisions replay. Conflicting decisions return 409. |
| `POST /api/v1/suggestions/decision` | Supply `matter_id` and two distinct `entry_ids` with the same decision fields. Optional `feedback` accepts `duplicate`, `distinct` or null. Rails rechecks the pair and computes its features under the matter lock. A stale suggestion or a replay with different feedback returns 409. |
| `GET /lab/feedback` | Reviewer session only. Downloads JSON for labelled suggestions in the reviewer’s workspace. The export omits notes, names, record IDs, decision text and fees. |
| `GET /api/v1/account` | Returns the paired timekeeper and available matters for a valid device token. |

Invalid inputs return 422. An invalid bearer token returns 401, a disallowed role returns 403 and an out-of-scope matter or review returns 404.

## Verify

[GitHub Actions](.github/workflows/verify.yml) runs three independent jobs on pull requests and pushes to `main`. Each job can run locally from the project root using [bin/ci](bin/ci).

| Command | Environment | Checks |
| --- | --- | --- |
| `bin/ci ledger` | Docker Compose and Node 24 | Start fresh MySQL and Redis volumes, check Rails loading, run Minitest, generate a PDF with Sidekiq, exercise Chromium and replay an offline mobile upload against Rails. The job tears down only its temporary Compose stack. |
| `bin/ci model` | Python 3.12 with `evaluation/requirements.txt` and Ruby | Verify the frozen model, data splits and local Clio setup with fictional inputs. |
| `bin/ci mobile` | Node 24 after `npm ci --prefix mobile` | Run SQLite tests, type-check and export the Expo iOS bundle. |

Once all three pass on `main`, `bin/ci package` creates a source ZIP with the demos and a SHA-256 checksum. Download them from **Actions → Verify and package → Artifacts** for 14 days. The workflow has read-only repository access and requires no Clio credentials. The development app stays on loopback.

### Run individual checks

With Compose running, execute the following commands. The smoke profile builds a separate image with Chromium. The optional mobile integration runs on native hosts with Node 24.

```sh
docker compose exec app bin/rails test
docker compose exec app bin/check-worker
docker compose --profile smoke run --build --rm smoke
```

For native checks on the prepared Mac, run from this directory. On another native host, use the activated environment above and omit the first line inside the subshell.

```sh
(
  source .local/env.sh
  bin/rails test
  bin/rails zeitwerk:check
  bin/check-worker
  bin/smoke
  python3 test/system/clio_setup.py
  python3 -m unittest discover -s evaluation
  python3 evaluation/experiment.py select
  python3 evaluation/experiment.py test
  cd mobile
  npm ci
  npm test
  npm run typecheck
  npm run check:bundle
)
```

The Python commands reproduce the [frozen model and comparison](evaluation/README.md). Keep this test set for replication and use fresh matters for future model choices. Use `bin/smoke --record tmp/walkthrough.webm` to record the guided flow and model comparison. The browser and worker checks share the separate `ledgerlens_browser` database. Run them sequentially. They never reset the development workspace.

### Observed locally

| Check | Result |
| --- | --- |
| Rails 8.1.4.1, MySQL 9.7.4, Minitest | 48 tests and 468 assertions passed on both macOS and Docker on Linux ARM64 |
| Concurrent writers on independent MySQL connections | All six race tests passed five additional consecutive runs |
| Chromium with CSRF protection | Both decisions, lost acknowledgement, replay, manual logging, search, filters, workspace switch, model controls, invoice revision and sample imports passed. The review desk fits ten widths from 320 to 1440 pixels. History, the expanded Clio setup and the suggested pair preview passed at five widths |
| Redis 8.12.2 and Sidekiq 8.1.8 | Real worker stored a two-line CAD 90 PDF. A separate failure-injection test verified reuse after a crash |
| iOS Simulator | [Recorded a real app termination and relaunch](docs/ios-recovery.mp4) with simulated connectivity loss. Rails returned 201 on creation and 200 on replay. The [final draft](docs/ios-receipt.png) shows one 21-second entry and one creation event for CAD 1.05 |
| Mobile automation | TypeScript, iOS Expo export and seven SQLite tests passed. A separate Node process and Rails test used a 15-minute interval and verified one CAD 45 entry after two reconnects |
| Clio Manage | A live Canadian trial authorized read-only Activities access. The first import and two repeat syncs kept two distinct entries totalling 65 minutes, with no charges or reviews. Automated tests cover refresh, pagination, changes, missing records, hidden durations, signed notifications and renewal |
| Search | MySQL p95 was 1.28 ms and Elasticsearch p95 was 4.52 ms on 120 pairs of synthetic queries. Both returned identical IDs |
| Python and scikit-learn | Twelve tests passed. The [synthetic comparison](evaluation/comparison.json) reports 1,339 of 1,471 duplicate pairs found, 41 false alerts and 132 missed pairs. A separate test passed a fictional reviewer label from Rails to an offline training run |
| Manual inspection | Inspected desktop and phone-size browser renders, the captured walkthrough and the rendered invoice. PDF text extraction confirmed two $45 lines and a $90 total |

The Docker check started a separate stack with fresh volumes and repeated the Rails, PDF worker and Chromium checks. The mobile and model suites ran on the Mac. The iOS recording uses simulated connectivity loss. Physical airplane mode remains untested. The [Canadian trial](docs/clio.md) covered read-only OAuth and manual sync. Webhook delivery and renewal were exercised locally with simulated requests. No client data or private credentials are included.
