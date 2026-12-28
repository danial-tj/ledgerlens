require "test_helper"

class HistoryTest < ActionDispatch::IntegrationTest
  setup do
    setup_ledger
    @entry = add(@a.merge(note: "Draft 50%_! agreement")).entry
    add(@b.merge(note: "Draft 5000 agreement"))
    post "/demo/identity", params: { identity: @reviewer.demo_key }, as: :json
  end

  test "filter by literal note and scoped IDs with inclusive UTC boundaries" do
    get history_path, params: { q: "50%_!", matter: @matter.id, staff: @writer.id, from: "2027-01-12", to: "2027-01-12" }
    assert_response :success
    assert_select ".history-row", 1
    assert_select ".history-row strong", @entry.note
    get history_path, params: { to: "2027-01-11" }
    assert_select ".history-row", 0
    get history_path, params: { from: "2027-02-30" }
    assert_response 422
    get history_path, params: { from: "2027-01-13", to: "2027-01-12" }
    assert_response 422
  end

  test "history hides excluded, removed and other workspace data" do
    third = add(@c).entry
    DecideReview.call(@reviewer, Review.sole.id, exclude(third.id))
    get history_path
    assert_select ".history-row", 2
    get history_path, params: { state: "excluded" }
    assert_select ".history-row.excluded", 1
    get history_path, params: { matter: @other.id }
    assert_response :not_found
    get history_path, params: { staff: Membership.find_by!(demo_key: "north-timekeeper").id }
    assert_response :not_found
    post "/demo/identity", params: { identity: "north-reviewer" }, as: :json
    get history_path, params: { state: "all" }
    assert_select ".history-row", 0
    assert_not_includes response.body, @entry.note
  end

  test "paging across identical start times keeps every result exactly once" do
    26.times { |i| add(@a.merge(client_entry_id: SecureRandom.uuid, note: "File #{i}")) }
    get history_path, params: { q: "File", page: 1 }
    assert_select ".history-row", 25
    assert_select "nav[aria-label='History pages'] a", "Next"
    first_page = css_select(".history-row").map { |a| a["href"] }
    get history_path, params: { q: "File", page: 2 }
    assert_select ".history-row", 1
    assert_select "nav[aria-label='History pages'] a", "Previous"
    assert_equal 26, (first_page + css_select(".history-row").map { |a| a["href"] }).uniq.size
  end

  test "reset sample records leave no search hits" do
    other = @writer.workspace.matters.find_by!(reference: "MAT-1043")
    original = add(@b.merge(client_entry_id: SecureRandom.uuid, matter_id: other.id, note: "Survives")).entry
    RecordTime.call(@writer, @c, sample_key: "C")
    assert_equal 1, BillingHistory.call(@writer, q: "Client call").count
    DemoScenario.restart!(@writer)
    assert_equal 0, BillingHistory.call(@writer, q: "Client call").count
    assert_includes BillingHistory.call(@writer, q: "Survives").rows, original
  end
end
