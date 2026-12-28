require "test_helper"

class InvoiceTest < ActiveSupport::TestCase
  setup { setup_ledger }

  test "blocks pending reviews, checks submitted IDs and freezes only the selected active lines" do
    a = add(@a).entry
    c = add(@c).entry
    assert_raises(LedgerError) { FreezeInvoice.call(@reviewer, @matter.id, [a.id, c.id]) }
    DecideReview.call(@reviewer, Review.sole.id, exclude(c.id))
    assert_raises(LedgerError) { FreezeInvoice.call(@reviewer, @matter.id, [a.id, c.id]) }
    assert_raises(LedgerError) { FreezeInvoice.call(@writer, @matter.id, [a.id]) }
    invoice = FreezeInvoice.call(@reviewer, @matter.id, [a.id])
    assert_equal 4500, invoice.snapshot["total_cents"]
    assert_empty Invoice.available(@matter)
    @matter.update!(hourly_rate_cents: 100)
    assert_equal 18000, invoice.reload.snapshot["lines"].sole["hourly_rate_cents"]
    add(@c.merge(client_entry_id: SecureRandom.uuid))
    assert_raises(LedgerError) { DecideReview.call(@reviewer, Review.pending.sole.id, exclude(a.id)) }
  end

  test "a worker crash after storage does not rewrite the PDF on retry" do
    entry = add(@a).entry
    invoice = FreezeInvoice.call(@reviewer, @matter.id, [entry.id])
    job = invoice.invoice_exports.sole
    worker = InvoiceWorker.new
    def worker.acknowledge(_export)
      raise "simulated crash"
    end
    assert_raises(RuntimeError, "simulated crash") { worker.perform(job.id) }
    original = job.reload.document
    assert original.start_with?("%PDF-")
    assert_nil job.completed_at
    Open3.stub(:capture3, ->(*) { flunk "PDF regenerated" }) do
      2.times { InvoiceWorker.new.perform(job.id) }
    end
    assert_equal original, job.reload.document
    assert job.completed_at
    assert_equal 1, invoice.invoice_exports.count
  end

  test "concurrent memo editing preserves the saved memo and previous PDF job" do
    invoice = FreezeInvoice.call(@reviewer, @matter.id, [add(@b).entry.id])
    FreezeInvoice.edit(@reviewer, @matter.id, invoice.id, 0, "Initial review")
    conflict = assert_raises(LedgerError) { FreezeInvoice.edit(@reviewer, @matter.id, invoice.id, 0, "Overwrite") }
    assert_equal "stale_version", conflict.code
    assert_equal "Initial review", invoice.reload.memo
    assert_equal [[1, ""], [2, "Initial review"]], invoice.invoice_exports.order(:id).pluck(:version, :memo)
  end
end
