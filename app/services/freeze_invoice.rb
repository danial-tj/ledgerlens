class FreezeInvoice
  def self.call(actor, matter_id, submitted_ids)
    LedgerError.require_role!(actor.reviewer?)
    Matter.transaction do
      matter = Matter.where(workspace_id: actor.workspace_id).lock.find(Submission.identifier(matter_id))
      if matter.reviews.pending.exists?
        raise LedgerError.new("review_required", "Resolve all pending reviews first.", 409)
      end
      entries = Invoice.available(matter).includes(:timekeeper).to_a
      ids = Array(submitted_ids).map { |id| Submission.identifier(id) }.sort
      if entries.empty? || ids != entries.map(&:id)
        raise LedgerError.new("draft_changed", "The available entries have changed. Check the updated draft.", 409)
      end
      snapshot = { client: matter.client, reference: matter.reference, matter: matter.name,
        workspace: actor.workspace.name, currency: matter.currency,
        total_cents: entries.sum(&:amount_cents), lines: entries.map(&:snapshot) }
      invoice = matter.invoices.create!(reviewer: actor, snapshot: snapshot)
      entries.each { |entry| invoice.reservations.create!(time_entry: entry) }
      invoice.schedule!
      invoice
    end
  end

  def self.edit(actor, matter_id, id, version, memo)
    LedgerError.require_role!(actor.reviewer?)
    unless memo.is_a?(String) && memo.size <= 240
      raise LedgerError.new("invalid_memo", "Use a memo of up to 240 characters.")
    end
    Matter.transaction do
      matter = Matter.where(workspace_id: actor.workspace_id).lock.find(Submission.identifier(matter_id))
      invoice = matter.invoices.lock.find(Submission.identifier(id))
      unless version.to_s == invoice.lock_version.to_s
        raise LedgerError.new("stale_version", "Someone updated this invoice. Compare both memos before saving.", 409)
      end
      if invoice.memo != memo
        invoice.update!(memo: memo)
        invoice.schedule!
      end
      invoice
    end
  end
end
