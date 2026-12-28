Sidekiq.configure_server do |config|
  config.on(:startup) do
    InvoiceExport.outstanding.select(:id).find_each(&:enqueue)
  end
end
