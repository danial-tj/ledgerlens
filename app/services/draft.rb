class Draft
  def self.read(actor, matter_id)
    # One repeatable-read snapshot keeps the list, review flags and total in sync.
    Matter.transaction do
      matter = actor.workspace.matters.find(Submission.identifier(matter_id))
      entries = matter.time_entries.includes(:timekeeper, :imported_activity).order(:id).map do |entry|
        entry.snapshot.merge(source_id: entry.imported_activity&.external_id)
      end
      reviews = matter.reviews.pending.order(:id).map(&:snapshot)
      active = entries.select { |row| row[:included] }
      total = active.sum { |row| row[:amount_cents] }
      # If A/B, A/C and B/C are open, only B and C are possible extra lines.
      extra_ids = reviews.map { |review| review[:entry_ids].last }.to_set
      exposure = active.sum { |row| extra_ids.include?(row[:id]) ? row[:amount_cents] : 0 }
      entries.each { |row| row[:without_cents] = total - row[:amount_cents] if row[:included] }
      { matter_id: matter.id, currency: matter.currency, total_cents: total, under_review_cents: exposure,
        billable_seconds: active.sum { |row| row[:duration_seconds] }, provisional: reviews.any?,
        entries: entries, pending_reviews: reviews,
        audit_events: matter.audit_events.includes(:actor, :review).order(id: :desc).map(&:snapshot) }
    end
  end
end
