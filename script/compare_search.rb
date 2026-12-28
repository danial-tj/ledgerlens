# Run only against a disposable test schema and a private, single-node local benchmark.
require "net/http"
require "etc"
raise "Use the test database" unless Rails.env.test? && ApplicationRecord.connection_db_config.database == "ledgerlens_test"

class SearchTrial
  ROWS = 10_000
  QUERIES = 120
  TERMS = ["client call", "contract review", "review memo", "filing deadline", "prepare evidence", "status report"].freeze

  def run
    @db = ApplicationRecord.connection
    @index = "ledgerlens-#{SecureRandom.hex(8)}"
    @es = Net::HTTP.start("searchbench", 9200, nil, read_timeout: 45)
    puts "MySQL #{@db.select_value("SELECT VERSION()")}, Elasticsearch #{send_request(:get, "/").dig("version", "number")}"
    puts "Synthetic rows #{ROWS}, measured pairs #{QUERIES}, one serial client"
    puts "Machine #{RUBY_PLATFORM}, vCPUs #{Etc.nprocessors}, #{File.read("/proc/meminfo")[/MemTotal: +([0-9]+)/, 1].to_i / 1024} MiB guest"
    @db.execute("CREATE TEMPORARY TABLE trial (id BIGINT PRIMARY KEY, workspace_id INT, matter_id INT, staff_id INT,
      started_at BIGINT, note VARCHAR(500), included BOOLEAN, INDEX (workspace_id,started_at,id), INDEX (matter_id, staff_id, started_at))")
    send_request(:put, "/#{@index}", settings: { number_of_shards: 1, number_of_replicas: 0, refresh_interval: "1s" },
      mappings: { properties: { note: { type: "text" }, id: { type: "long" }, started_at: { type: "long" } } })
    created = true
    seed
    send_request(:post, "/#{@index}/_refresh")
    cases = (0...QUERIES).map do |i|
      [TERMS[i % TERMS.size], 1 + (i / 6) % 4, 1 + (i / 6) % 2, 1_700_000_000 + (i % 7) * 86_400]
    end
    samples = { mysql: [], elastic: [] }
    (cases.take(12) + cases).each_with_index do |query, index|
      results = {}
      order = index.even? ? [:mysql, :elastic] : [:elastic, :mysql]
      order.each do |engine|
        start = now
        results[engine] = public_send(engine, *query)
        samples[engine] << (now - start) if index >= 12
      end
      raise "Different records for #{query.inspect}" unless results[:mysql].any? && results[:mysql] == results[:elastic]
    end
    samples.each do |engine, times|
      sorted = times.sort
      printf "%s p50 %.2f ms, p95 %.2f ms\n", engine, sorted[(QUERIES * 0.5).ceil - 1], sorted[(QUERIES * 0.95).ceil - 1]
    end
    check_changes
  ensure
    send_request(:delete, "/#{@index}") if created
    @es&.finish if @es&.started?
    @db&.execute("DROP TEMPORARY TABLE IF EXISTS trial")
  end

  def mysql(term, matter, staff, since)
    @db.select_values("SELECT id FROM trial WHERE workspace_id=1 AND included=1 AND matter_id=#{Integer(matter)}
      AND staff_id=#{Integer(staff)} AND started_at>=#{Integer(since)}
      AND note LIKE #{@db.quote("%#{term}%")} ORDER BY started_at DESC, id DESC LIMIT 25").map(&:to_i)
  end

  def elastic(term, matter, staff, since)
    filters = [{ term: { workspace_id: 1 } }, { term: { included: true } }, { term: { matter_id: matter } },
      { term: { staff_id: staff } }, { range: { started_at: { gte: since } } }, { match_phrase: { note: term } }]
    response = send_request(:post, "/#{@index}/_search", query: { bool: { filter: filters } },
      track_total_hits: false, _source: false, size: 25, sort: [{ started_at: "desc" }, { id: "desc" }])
    raise "Incomplete results" if response["timed_out"] || response.dig("_shards", "failed") != 0
    response.dig("hits", "hits").map { |h| h["_id"].to_i }
  end

  private

  def seed
    rng = Random.new(4217)
    (1..ROWS).each_slice(500) do |ids|
      rows = ids.map do |id|
        { id: id, workspace_id: id % 5 == 0 ? 2 : 1, matter_id: rng.rand(1..4), staff_id: rng.rand(1..2),
          started_at: 1_700_000_000 + id * 300, included: id % 11 != 0, note: "#{TERMS.sample(random: rng)} file #{id}" }
      end
      rows.concat([10_001,10_002,10_003].map { |id| { id: id, workspace_id: id == 10_002 ? 2 : 1,
        matter_id: 1, staff_id: 1, started_at: 1_800_000_000, included: id != 10_003, note: "access check" } }) if ids.first == 1
      columns = %i[id workspace_id matter_id staff_id started_at note included]
      sql = rows.map { |r| "(" + columns.map { |key| @db.quote(r.fetch(key)) }.join(",") + ")" }
      @db.execute("INSERT INTO trial (#{columns.join(",")}) VALUES #{sql.join(",")}")
      data = rows.map { |r| JSON.generate(index: { _id: r[:id] }) + "\n" + JSON.generate(r) }.join("\n") + "\n"
      raise "Indexing failed" if send_request(:post, "/#{@index}/_bulk", data)["errors"]
    end
  end

  def check_changes
    %i[mysql elastic].each do |engine|
      lookup = ->(text) { public_send(engine, text, 1, 1, 1_700_000_000) }
      raise "Scope failure" unless lookup.call("access check") == [10_001]
      start = now
      if engine == :mysql
        @db.execute("UPDATE trial SET note='visible edit' WHERE id=10001")
      else
        send_request(:post, "/#{@index}/_update/10001", doc: { note: "visible edit" })
      end
      until lookup.call("visible edit") == [10_001]
        raise "Edit timed out" if now - start > 10_000
        sleep 0.02
      end
      printf "%s edit visible in %.2f ms (20 ms polling)\n", engine, now - start
      if engine == :mysql
        @db.execute("DELETE FROM trial WHERE id=10001")
      else
        send_request(:delete, "/#{@index}/_doc/10001?refresh=wait_for")
      end
      raise "Removed record returned" if lookup.call("visible edit").any? || lookup.call("access check").any?
    end
    puts "PASS identical top 25, workspace, exclusion, edit and deletion checks"
  end

  def now
    Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond)
  end

  def send_request(verb, path, payload = nil)
    request = Net::HTTP.const_get(verb.capitalize).new(path)
    request.basic_auth("elastic", ENV.fetch("BENCH_PASSWORD"))
    if payload
      request["Content-Type"] = payload.is_a?(String) ? "application/x-ndjson" : "application/json"
      request.body = payload.is_a?(String) ? payload : JSON.generate(payload)
    end
    response = @es.request(request)
    raise "Search benchmark HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)
    JSON.parse(response.body)
  end
end

SearchTrial.new.run
