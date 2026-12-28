require "test_helper"

class LedgerTest < ActionDispatch::IntegrationTest
  setup do
    setup_ledger
    sign_in "harbour-timekeeper"
  end

  def sign_in(identity)
    post "/demo/identity", params: { identity: identity }, as: :json
    assert_response :success
  end

  def submit(data, expected = 201)
    post "/api/v1/time_entries", params: data, as: :json
    assert_response expected
    response.parsed_body
  end

  def decide(id, data, expected = 200)
    post "/api/v1/reviews/#{id}/decision", params: data, as: :json
    assert_response expected
    response.parsed_body
  end

  def check(entries, reviews, total, audits)
    get "/api/v1/matters/#{@matter.id}/draft", as: :json
    assert_response :success
    draft = response.parsed_body
    assert_equal [entries, reviews, total, audits], [
      draft["entries"].size, draft["pending_reviews"].size, draft["total_cents"], draft["audit_events"].size
    ]
    assert_equal reviews.positive?, draft["provisional"]
    assert_equal "CAD", draft["currency"]
    draft
  end

  test "the shortcut loads one sample, switches to reviewer and preserves a decision on retry" do
    post "/demo/sample", as: :json
    assert_response :success
    draft = check(3, 1, 13500, 3)
    match = draft["pending_reviews"].sole
    decide(match["id"], exclude(match["entry_ids"].last))
    post "/demo/sample", as: :json
    assert_response :success
    check(3, 0, 9000, 4)
  end

  test "a stale shortcut cannot overwrite a manual entry or load another firm's sample" do
    submit(@a.merge(client_entry_id: SecureRandom.uuid))
    post "/demo/sample", as: :json
    assert_response :conflict
    check(1, 0, 4500, 1)
    sign_in "north-timekeeper"
    post "/demo/sample", as: :json
    assert_response :forbidden
    assert_empty @other.time_entries
  end

  test "a sample failure rolls back the entire preview" do
    record = RecordTime.method(:call)
    fail_after_first = lambda do |writer, data, sample_key:|
      raise LedgerError.new("failed", "Interrupted") if sample_key == "B"
      record.call(writer, data, sample_key: sample_key)
    end
    RecordTime.stub(:call, fail_after_first) do
      post "/demo/sample", as: :json
      assert_response :unprocessable_entity
    end
    check(0, 0, 0, 0)
  end

  test "all six demo states, a lost response, two retries, decision and a later replay" do
    a = submit(@a)
    assert_equal [true, 4500, []], a.values_at("included", "amount_cents", "review_ids")
    check(1, 0, 4500, 1)
    2.times { assert_equal a, submit(@a, 200) }
    check(1, 0, 4500, 1)
    submit(@b)
    check(2, 0, 9000, 2)
    c = submit(@c)
    review = c["review_ids"].sole
    draft = check(3, 1, 13500, 3)
    assert_equal 4500, draft["under_review_cents"]
    assert_equal [a["id"], c["id"]], draft["pending_reviews"].sole["entry_ids"]
    sign_in "harbour-reviewer"
    data = exclude(c["id"])
    saved = decide(review, data)
    assert_equal saved, decide(review, data)
    decide(review, data.merge(reason: "Another decision"), 409)
    audit = check(3, 0, 9000, 4)["audit_events"].first
    assert_equal [13500, 9000, @reviewer.id, data[:reason]], audit.values_at("before_cents", "after_cents", "actor_id", "reason")
    sign_in "harbour-timekeeper"
    replay = submit(@c, 200)
    assert_equal [c["id"], false, []], replay.values_at("id", "included", "review_ids")
    check(3, 0, 9000, 4)
  end

  test "both decisions need human reasons and exclusion requires a pair member" do
    submit(@a)
    b = submit(@b)
    c = submit(@c)
    id = c["review_ids"].sole
    decide(id, exclude(c["id"]), 403)
    sign_in "harbour-reviewer"
    submit(@a, 403)
    decide(id, exclude(b["id"]), 422)
    decide(id, exclude(nil), 422)
    decide(id, exclude(c["id"], " "), 422)
    decide(id, { decision: "keep_both" }, 422)
    decide(id, { decision: "ignore", reason: "no" }, 422)
    choice = { decision: "keep_both", reason: "Two distinct services." }
    assert_equal decide(id, choice), decide(id, choice)
    decide(id, exclude(c["id"]), 409)
    check(3, 0, 13500, 4)
  end

  test "UTC equivalent replay, changed fields conflict and client cannot set rate or owner" do
    a = submit(@a.merge(hourly_rate_cents: 1, workspace_id: @other.workspace_id, timekeeper_id: @reviewer.id))
    assert_equal [@writer.id, 18000], a.values_at("timekeeper_id", "hourly_rate_cents")
    @matter.update!(hourly_rate_cents: 36000)
    same = @a.merge(started_at: "2027-01-12T04:00:00-05:00", ended_at: "2027-01-12T04:15:00-05:00")
    assert_equal a, submit(same, 200)
    assert_equal "uuid_conflict", submit(@a.merge(ended_at: @b[:ended_at]), 409)["error"]
    submit(@a.merge(note: "Client call "), 409)
    submit(@a.merge(matter_id: @writer.workspace.matters.last.id), 409)
    assert_equal 9000, submit(@b)["amount_cents"]
    check(2, 0, 13500, 2)
  end

  test "strict input and timestamps" do
    @a.keys.each { |key| submit(@a.except(key), 422) }
    ["2027-02-29T09:00:00Z", "2027-01-12T09:00:00", "2027-01-12T09:00:00.123Z",
     "2027-01-12T26:00:00Z", "2027-01-12T09:00:00+20:65", {}, nil].each do |time|
      submit(@a.merge(started_at: time), 422)
    end
    submit(@a.merge(client_entry_id: "abc"), 422)
    submit(@a.merge(ended_at: @a[:started_at]), 422)
    submit(@a.merge(started_at: @b[:started_at]), 422)
    submit(@a.merge(note: " "), 422)
    submit(@a.merge(matter_id: 0.1), 422)
    check(0, 0, 0, 0)
  end

  test "workspace boundaries cover writes, drafts, audit pages, decisions and demo controls" do
    submit(@a)
    c = submit(@c)
    sign_in "north-timekeeper"
    submit(@a, 404)
    post "/demo/restart", as: :json
    assert_response :forbidden
    get "/api/v1/matters/#{@matter.id}/draft", as: :json
    assert_response :not_found
    get "/audit", params: { matter_id: @matter.id }
    assert_response :not_found
    sign_in "north-reviewer"
    decide(c["review_ids"].sole, exclude(c["id"]), 404)
    post "/demo/identity", params: { identity: "admin" }, as: :json
    assert_response :not_found
    sign_in "harbour-reviewer"
    check(2, 1, 9000, 2)
  end

  test "restart only removes verified samples, source fields and manual records survive" do
    manual = submit(@b.merge(client_entry_id: SecureRandom.uuid))
    submit(@a.merge(sample_key: "C"), 422)
    submit(@a.merge(sample_key: "A"))
    submit(@c.merge(sample_key: "C"))
    sign_in "harbour-reviewer"
    decide(Review.last.id, exclude(TimeEntry.last.id))
    sign_in "harbour-timekeeper"
    post "/demo/restart", as: :json
    assert_response :success
    assert_equal manual["id"], check(1, 0, 4500, 1)["entries"].sole["id"]
    submit(@a.merge(sample_key: "A"))
    check(2, 0, 9000, 2)
  end

  test "browser forgery protection covers APIs and the session switcher" do
    original = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    submit(@a, 422)
    post "/demo/identity", params: { identity: "harbour-reviewer" }, as: :json
    assert_response 422
  ensure
    ActionController::Base.allow_forgery_protection = original
  end
end
