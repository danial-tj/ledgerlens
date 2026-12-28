require "test_helper"

class ConcurrencyTest < ActiveSupport::TestCase
  # Committed fixtures and a checkout per thread are necessary to exercise actual InnoDB locks.
  self.use_transactional_tests = false

  setup do
    clear_ledger
    setup_ledger
  end

  teardown { clear_ledger }

  def clear_ledger
    raise "Refusing to clear a non-test database" unless Rails.env.test? &&
      ApplicationRecord.connection_db_config.database == "ledgerlens_test"
    [ClioConnection, ImportedActivity, InvoiceExport, Reservation, Invoice, AuditEvent, Review, TimeEntry, Matter, Membership, Workspace].each(&:delete_all)
  end

  def race(*tasks)
    ready, start = Queue.new, Queue.new
    threads = tasks.map do |task|
      Thread.new do
        ApplicationRecord.connection_pool.with_connection do |db|
          ready << db.select_value("SELECT CONNECTION_ID()")
          start.pop
          task.call
        rescue LedgerError => e
          e
        end
      end
    end
    ids = tasks.map { ready.pop(timeout: 10) }
    tasks.size.times { start << true }
    assert_equal tasks.size, ids.compact.uniq.size
    threads.map(&:value)
  end

  test "simultaneous retries share a single operation and audit" do
    results = race(-> { add(@a) }, -> { add(@a) })
    assert_equal 1, results.count(&:created)
    assert_equal 1, results.map { |r| r.entry.id }.uniq.size
    assert_equal [1, 1, 0], [TimeEntry.count, AuditEvent.count, Review.count]
  end

  test "distinct simultaneous IDs open one ordered pair" do
    race(-> { add(@a) }, -> { add(@c) })
    assert_equal TimeEntry.order(:id).ids, Review.sole.pair
    assert_equal 2, AuditEvent.count
  end

  test "unique index serializes a UUID across different matter locks" do
    other_id = @writer.workspace.matters.last.id
    results = race(-> { add(@a) }, -> { add(@a.merge(matter_id: other_id)) })
    assert_equal 409, results.grep(LedgerError).sole.status
    assert_equal [1, 1], [TimeEntry.count, AuditEvent.count]
  end

  test "two simultaneous invoice requests reserve each entry once" do
    ids = [add(@a).entry.id, add(@b).entry.id]
    task = -> { FreezeInvoice.call(@reviewer, @matter.id, ids) }
    results = race(task, task)
    assert_equal 409, results.grep(LedgerError).sole.status
    assert_equal [1, 2, 1], [Invoice.count, Reservation.count, InvoiceExport.count]
    assert_equal 9000, Invoice.sole.snapshot["total_cents"]
  end

  test "concurrent advisory decisions materialize one pair and one decision" do
    matter = DemoScenario.shifted!(@reviewer)
    ids = matter.time_entries.order(:id).ids
    data = { matter_id: matter.id, entry_ids: ids }
    results = race(-> { DecideReview.suggested(@reviewer, data.merge(exclude(ids.last))) },
      -> { DecideReview.suggested(@reviewer, data.merge(decision: "keep_both", reason: "Distinct work")) })
    assert_equal 409, results.grep(LedgerError).sole.status
    assert_equal ids, Review.sole.pair
    assert_equal 3, AuditEvent.count
    assert_equal Review.sole.status == "exclude" ? 4500 : 9000, matter.total_cents
  end

  test "opposing decisions have one winner, one conflict and no replay side effects" do
    add(@a)
    entry = add(@c).entry
    id = Review.sole.id
    choices = [exclude(entry.id), { decision: "keep_both", reason: "Two services" }]
    results = race(*choices.map { |data| -> { DecideReview.call(@reviewer, id, data) } })
    assert_equal 409, results.grep(LedgerError).sole.status
    saved = results.grep(Review).sole
    total = saved.status == "exclude" ? 4500 : 9000
    winner = choices.find { |data| data[:decision] == saved.status }
    DecideReview.call(@reviewer, id, winner)
    assert_equal total, @matter.total_cents
    assert_equal 3, AuditEvent.count
    assert_equal total, AuditEvent.last.after_cents
  end
end
