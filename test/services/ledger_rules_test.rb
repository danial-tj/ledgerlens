require "test_helper"

class LedgerRulesTest < ActiveSupport::TestCase
  setup { setup_ledger }

  test "audit failure rolls back both insertion and matching" do
    add(@a)
    AuditEvent.stub(:create!, ->(*) { raise "simulated disk failure" }) do
      assert_raises(RuntimeError) { add(@c) }
    end
    assert_equal [1, 0, 1], [TimeEntry.count, Review.count, AuditEvent.count]
    assert_equal 1, add(@c).review_ids.size
    assert_equal [2, 1, 2], [TimeEntry.count, Review.count, AuditEvent.count]
  end

  test "round once per line including overnight and exact half cents" do
    @matter.update!(hourly_rate_cents: 9000)
    result = add(@a.merge(started_at: "2027-01-12T23:59:59Z", ended_at: "2027-01-13T00:00:00Z"))
    assert_equal 3, result.entry.amount_cents
    @matter.update!(hourly_rate_cents: 1800)
    add(@b.merge(ended_at: "2027-01-12T11:00:01Z"))
    assert_equal 1, TimeEntry.last.amount_cents
    assert_equal 4, @matter.total_cents
    assert_equal 0, TimeEntry.line_amount(1799, 1)
    assert_raises(ActiveRecord::ReadonlyAttributeError) { result.entry.update!(note: "Rewritten") }
  end

  test "three matching IDs create three unique pairs, excluding one supersedes only its siblings" do
    a = add(@a).entry
    c = add(@c).entry
    d = add(@c.merge(client_entry_id: SecureRandom.uuid, note: "Different wording")).entry
    draft = Draft.read(@writer, @matter.id)
    assert_equal [13500, 9000, 3], [draft[:total_cents], draft[:under_review_cents], draft[:pending_reviews].size]
    id = Review.order(:id).first.id
    DecideReview.call(@reviewer, id, exclude(a.id))
    assert_equal [c.id, d.id], Review.pending.sole.pair
    assert_equal 1, Review.where(status: "superseded").count
    assert_equal 1, AuditEvent.last.related_review_ids.size
    assert_equal 9000, @matter.total_cents
    assert_equal 2, add(@a.merge(client_entry_id: SecureRandom.uuid)).review_ids.size
  end

  test "another timekeeper or matter cannot trigger the match rule" do
    add(@a)
    teammate = @writer.workspace.memberships.create!(name: "Jess", role: "timekeeper")
    add(@a, teammate)
    add(@c.merge(matter_id: @writer.workspace.matters.last.id))
    assert_empty Review.all
  end
end
