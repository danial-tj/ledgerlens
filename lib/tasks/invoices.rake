namespace :invoices do
  desc "Re-enqueue pending invoice exports after a queue outage"
  task recover: :environment do
    InvoiceExport.outstanding.select(:id).find_each(&:enqueue)
  end
end
