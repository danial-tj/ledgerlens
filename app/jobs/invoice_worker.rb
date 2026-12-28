require "open3"

class InvoiceWorker
  include Sidekiq::Job
  sidekiq_options queue: Rails.env.test? ? "ledgerlens_test" : "default"

  def perform(id)
    export = InvoiceExport.find_by(id: id)
    return unless export && !export.completed_at

    # Store exactly one PDF per version. A redelivery after this commit only acknowledges it.
    export.with_lock do
      unless export.document
        frozen = export.invoice.snapshot.merge("version" => export.version, "memo" => export.memo,
          "id" => export.invoice_id, "created" => export.created_at.to_date.iso8601)
        pdf, error, status = Open3.capture3("python3", Rails.root.join("script/render_invoice.py").to_s,
          stdin_data: JSON.generate(frozen), binmode: true)
        raise "PDF generation failed: #{error.lines.last}" unless status.success? && pdf.start_with?("%PDF-")
        export.update!(document: pdf)
      end
    end
    acknowledge(export)
  end

  private

  def acknowledge(export)
    InvoiceExport.outstanding.where(id: export.id).update_all(completed_at: Time.current)
  end
end
