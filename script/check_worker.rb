# Run with bin/check-worker. Keep the end-to-end job and its database out of development.
raise "Expected the browser test database" unless Rails.env.test? &&
  ApplicationRecord.connection_db_config.database == "ledgerlens_browser"
writer = Membership.find_by!(demo_key: "harbour-timekeeper")
reviewer = Membership.find_by!(demo_key: "harbour-reviewer")
matter = writer.workspace.matters.find_by!(reference: DemoScenario::REFERENCE)
DemoScenario.restart!(writer)
DemoScenario.payloads(matter).each { |key, row| RecordTime.call(writer, row, sample_key: key) }
review = matter.reviews.pending.sole
DecideReview.call(reviewer, review.id, decision: "exclude", reason: "Repeated recording", target_entry_id: review.second_entry_id)
invoice = FreezeInvoice.call(reviewer, matter.id, Invoice.available(matter).ids)
export = invoice.invoice_exports.sole
100.times do
  break if export.reload.completed_at
  sleep 0.2
end
raise "Worker did not complete" unless export.completed_at && export.document.start_with?("%PDF-")
raise "Unexpected total" unless invoice.snapshot["total_cents"] == 9000
path = Rails.root.join("tmp/pdfs/example.pdf")
FileUtils.mkdir_p(path.dirname)
path.binwrite(export.document)
puts "PASS persisted export #{export.id} via Redis and Sidekiq, CAD 90.00, #{export.document.bytesize} bytes"
