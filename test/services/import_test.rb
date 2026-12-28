require "test_helper"

class ImportTest < ActiveSupport::TestCase
  setup { setup_ledger }

  test "a date-only activity stays out of matching and repeated imports preserve the decision" do
    rows = FixtureImport.call(@reviewer)
    assert_nil rows.last.time_entry
    assert_equal [3, 2, 1], [ImportedActivity.count, TimeEntry.count, Review.count]
    entry = rows.second.time_entry
    DecideReview.call(@reviewer, Review.sole.id, exclude(entry.id))
    FixtureImport.call(@reviewer)
    assert_equal [3, 2, 1, 3], [ImportedActivity.count, TimeEntry.count, Review.count, AuditEvent.count]
    assert_not entry.reload.included?
    changed = FixtureImport.rows.second.merge("note" => "New description")
    imported = FixtureImport.call(@reviewer, [changed]).sole
    assert imported.changed_at_source?
    assert_equal "New description", imported.latest["note"]
    assert_equal "Filing preparation", imported.time_entry.note
    assert_not imported.time_entry.included?
    assert_equal @reviewer, AuditEvent.first.actor
  end

  test "only the mapped workspace reviewer may import" do
    assert_raises(LedgerError) { FixtureImport.call(@writer) }
    assert_raises(ActiveRecord::RecordNotFound) { FixtureImport.call(Membership.find_by!(demo_key: "north-reviewer")) }
    assert_raises(ActiveRecord::RecordNotFound) do
      FixtureImport.call(@reviewer, [FixtureImport.rows.first.merge("staff" => "someone-else")])
    end
    assert_empty ImportedActivity.all
  end
end
