# Billing history and search measurements

[Billing history](http://127.0.0.1:3100/history) looks up entries by client matter, timekeeper, note, inclusive UTC date range and billing state. By default it shows included entries. Select **Excluded** to inspect a removal. Click a result to jump to the record in the review desk. The keyboard finder also offers note search.

![Billing history showing three client calls ordered by time](billing-history.png)

[The Rails query](../app/services/billing_history.rb) starts from the current workspace, scopes the matter and timekeeper joins, escapes wildcard characters and returns 25 rows per page. The record ID breaks ties when start times match. Count, rows and pending flags share a database transaction. The tests cover literal punctuation, other workspaces, excluded records, removed samples and tied timestamps.

## Experiment

MySQL remains the search engine in LedgerLens. It was faster for the small, structured workload below. Keeping search on the primary database also lets a reviewer see a committed change immediately.

| Engine | Median query | 95th percentile | One edit visible after |
| --- | ---: | ---: | ---: |
| MySQL 9.7.4 | 0.73 ms | 1.28 ms | 5.87 ms |
| Elasticsearch 9.6.0 | 2.80 ms | 4.52 ms | 877.87 ms |

- One local Linux ARM64 guest with 3 virtual CPUs and 3,896 MiB of RAM. Both services ran in Docker. Elasticsearch used a 384 MiB heap, one shard, zero replicas and a one-second refresh interval.
- The [runner](../script/compare_search.rb) generated 10,000 entries from seed 4217 and three extra records for visibility checks. Each engine received the same entries and filters. It warmed up 12 pairs of queries, then timed 120 pairs from a single client, alternating which engine ran first.
- Each query selected up to 25 most recent IDs by workspace, matter, timekeeper, start date, included state and one of six phrases. MySQL used a literal substring query. Elasticsearch used a phrase filter. Every ordered result set matched for this vocabulary. Both engines passed cross-workspace, excluded-record, edit and deletion checks.
- Timings include the Ruby client and transport. The edit measurement includes one write and polling at 20 ms intervals until the first successful match. This was one edit per engine. The benchmark uses a temporary table and a disposable index. Production joins, background index propagation, access-control changes, varied natural language and concurrent users are outside this measurement.

## Repeat

Start the project with Docker Compose, then run `bin/compare-search` from the project directory. It needs the Docker Compose plugin, OpenSSL, the test database and enough memory for a second search engine. The [benchmark profile](../compose.search.yaml) publishes no search port. The script generates a new password, creates a temporary test table and random index, then drops them and stops the search node. The normal app does not depend on Elasticsearch.

[Captured run](test-output.txt) · [History integration tests](../test/integration/history_test.rb)
