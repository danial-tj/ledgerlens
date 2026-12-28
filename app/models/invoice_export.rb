class InvoiceExport < ApplicationRecord
  belongs_to :invoice
  attr_readonly :invoice_id, :version, :memo
  scope :outstanding, -> { where(completed_at: nil) }
  after_create_commit :enqueue

  def enqueue
    return if Rails.env.test? && ENV["RUN_WORKER"] != "1"
    InvoiceWorker.perform_async(id)
  rescue RedisClient::Error => error
    # The committed row is our outbox. A worker restart or a sweep re-enqueues it.
    Rails.logger.warn("Invoice export #{id} pending after #{error.class}")
  end

  def filename
    "invoice-#{invoice_id}-v#{version}.pdf"
  end
end
