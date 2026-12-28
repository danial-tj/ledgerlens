require "test_helper"

class SuggestionsTest < ActionDispatch::IntegrationTest
  setup do
    setup_ledger
    post "/demo/identity", params: { identity: @reviewer.demo_key }, as: :json
    @one = add(@a).entry
    @two = add(@c.merge(started_at: "2027-01-12T09:03:00Z", ended_at: "2027-01-12T09:18:00Z",
      note: "Call w client")).entry
    @pair = { matter_id: @matter.id, entry_ids: [@two.id, @one.id] }
    @keep = { decision: "keep_both", reason: "Separate clients on the call" }
  end

  def decide(choice, status = 200)
    post "/api/v1/suggestions/decision", params: @pair.merge(choice), as: :json
    assert_response status
  end

  test "scoring matches the frozen Python result and scanning cannot block invoices" do
    score = DuplicateSuggestions.for(@matter).sole
    parts = score.fetch(:contributions)
    assert_equal DuplicateSuggestions::LABELS.keys.sort, parts.keys.sort
    logit = DuplicateSuggestions::RULE.dig("model", "intercept") + parts.values.sum
    assert_in_delta score[:score], 1 / (1 + Math.exp(-logit)), 1e-12
    assert_operator parts["containment"], :>, 0
    assert_operator parts["note_similarity"], :<, 0
    assert_in_delta 0.9895882781616341, score[:score], 1e-10
    assert_equal [720, 180, 100], score.values_at(:shared, :delay, :coverage)
    get root_path, params: { matter_id: @matter.id }
    assert_select ".advisory", count: 0
    get root_path, params: { matter_id: @matter.id, similar: 1 }
    assert_select ".advisory", text: /0.990/
    assert_select ".provisional", count: 0
    assert_equal [0, 2, 9000], [Review.count, AuditEvent.count, @matter.total_cents]
    FreezeInvoice.call(@reviewer, @matter.id, @pair[:entry_ids])
    assert_empty DuplicateSuggestions.for(@matter)
    decide(exclude(@one.id), 409)
    assert_empty Review.all
  end

  test "feedback is opt-in, retry-safe, and independent of the invoice choice" do
    2.times { decide(@keep.merge(feedback: "duplicate", score: 0, features: { fake: 10 })) }
    assert_equal "duplicate", response.parsed_body["feedback"]
    assert_equal 9000, @matter.total_cents
    assert_equal 3, AuditEvent.count
    assert_equal({ "duplicate" => 1 }, ModelFeedback.new(@reviewer).counts)
    decide(@keep.merge(feedback: "distinct"), 409)
    decide(@keep, 409)
    get model_feedback_path
    assert_response :success
    assert_match(/attachment/, response.headers["Content-Disposition"])
    assert_match(/no-store/, response.headers["Cache-Control"])
    data = JSON.parse(response.body)
    row = data.fetch("rows").sole
    assert_equal %w[features group label score threshold version], row.keys.sort
    assert_equal DuplicateSuggestions::LABELS.keys.sort, row["features"].keys.sort
    assert_equal [1, "duplicate", 2, 0.75], row.values_at("group", "label", "version", "threshold")
    assert_in_delta 0.9895882781616341, row["score"], 1e-10
    refute_match(/Separate clients|Call w client|Patel|Harbour|amount|fake/, response.body)
  end

  test "skipped labels and required reviews do not enter training data" do
    decide(exclude(@two.id))
    assert_equal({ nil => 1 }, ModelFeedback.new(@reviewer).counts)
    assert_empty ModelFeedback.new(@reviewer).export[:rows]
    assert_nil Review.sole.feedback
    copy = add(@c.merge(client_entry_id: SecureRandom.uuid)).entry
    DecideReview.call(@reviewer, Review.pending.sole.id, exclude(copy.id))
    assert_equal({ nil => 1 }, ModelFeedback.new(@reviewer).counts)
  end

  test "invalid input and cancelled decisions cannot create feedback" do
    decide(@keep.merge(feedback: ["duplicate"]), 422)
    decide(@keep.merge(feedback: "other"), 422)
    decide(exclude(@two.id, " ").merge(feedback: "distinct"), 422)
    assert_empty Review.all
    assert_empty ModelFeedback.new(@reviewer).counts
  end

  test "feedback stays inside the reviewer workspace" do
    decide(@keep.merge(feedback: "distinct"))
    get lab_path
    assert_select ".feedback-summary dd", text: "1", count: 1
    post "/demo/identity", params: { identity: @writer.demo_key }, as: :json
    get lab_path
    assert_select ".feedback-summary", count: 0
    get model_feedback_path
    assert_response :forbidden
    post "/demo/identity", params: { identity: "north-reviewer" }, as: :json
    get model_feedback_path, params: { workspace_id: @reviewer.workspace_id }
    assert_response :success
    assert_empty JSON.parse(response.body)["rows"]
  end

  test "only reviewers may decide and both entry IDs must be in the same authorized matter" do
    post "/demo/identity", params: { identity: @writer.demo_key }, as: :json
    get root_path, params: { matter_id: @matter.id, similar: 1 }
    assert_select ".advisory, .scan-link", count: 0
    decide(@keep, 403)
    post "/demo/identity", params: { identity: "north-reviewer" }, as: :json
    decide(@keep, 404)
    post "/demo/identity", params: { identity: @reviewer.demo_key }, as: :json
    third = add(@b.merge(matter_id: @writer.workspace.matters.last.id)).entry
    decide(@keep.merge(entry_ids: [@one.id, third.id]), 404)
    decide(@keep.merge(entry_ids: [@one.id, @one.id]), 422)
    decide(@keep.merge(entry_ids: "bad"), 422)
    assert_empty Review.all
  end

  test "decisions are atomic, replayable, auditable and never suggested again" do
    decide(exclude(@two.id, " "), 422)
    decide(exclude(@two.id + 10), 422)
    assert_empty Review.all
    2.times { decide(exclude(@two.id)) }
    decide(@keep, 409)
    assert_equal [@one.id, @two.id], Review.sole.pair
    assert_match(/model v2/, Review.sole.reason)
    assert_equal [3, 4500, false], [AuditEvent.count, @matter.total_cents, @two.reload.included]
    assert_empty DuplicateSuggestions.for(@matter)
    get audit_path(matter_id: @matter.id)
    assert_select ".event-meta", count: 3
    assert_match(/Suggested by model v2/, response.body)
  end

  test "exact and unrelated pairs cannot be forced through the recommendation API" do
    far = add(@b).entry
    decide(@keep.merge(entry_ids: [@one.id, far.id], score: 1), 409)
    duplicate = add(@c.merge(client_entry_id: SecureRandom.uuid)).entry
    decide(@keep.merge(entry_ids: [@one.id, duplicate.id]), 409)
    decide(@keep, 409)
    assert_equal "pending", Review.sole.status
    assert_equal 18000, @matter.total_cents
  end

  test "sample is independent and keep both survives repeated visits" do
    2.times do
      post "/demo/shifted"
      assert_response :see_other
      follow_redirect!
      assert_select ".advisory", count: 1
    end
    sample = @writer.workspace.matters.find_by!(reference: "MAT-1044")
    assert_equal 2, sample.time_entries.size
    2.times { decide(@keep.merge(matter_id: sample.id, entry_ids: sample.time_entries.ids)) }
    post "/demo/shifted"
    follow_redirect!
    assert_select ".advisory", count: 0
    assert_select ".resolved", text: /Kept both/
    assert_equal [9000, 9000, 1], [@matter.total_cents, sample.total_cents, Review.count]
  end
end
