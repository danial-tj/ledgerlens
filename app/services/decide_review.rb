class DecideReview
  def self.call(actor, id, data)
    LedgerError.require_role!(actor.reviewer?)
    workspace = actor.workspace
    # Do the routing lookup before the transaction to avoid an old InnoDB read view.
    matter_id = workspace.reviews.find(Submission.identifier(id)).matter_id

    Matter.transaction do
      matter = workspace.matters.lock.find(matter_id)
      review = matter.reviews.lock.find(id)
      resolve(actor, matter, review, data)
    end
  end

  # Materialize a suggested pair only when a reviewer confirms a decision.
  # Recheck membership, eligibility and the score after taking the regular matter lock.
  def self.suggested(actor, data)
    LedgerError.require_role!(actor.reviewer?)
    label = data[:feedback]
    unless label.nil? || %w[duplicate distinct].include?(label)
      raise LedgerError.new("invalid_feedback", "Choose same work, separate work or skip feedback.")
    end
    ids = data[:entry_ids]
    unless ids.is_a?(Array) && ids.length == 2
      raise LedgerError.new("invalid_pair", "Select two different entries.")
    end
    ids = ids.map { |id| Submission.identifier(id) }.sort
    raise LedgerError.new("invalid_pair", "Select two different entries.") if ids.first == ids.last
    Matter.transaction do
      matter = actor.workspace.matters.lock.find(Submission.identifier(data[:matter_id]))
      key = { first_entry_id: ids.first, second_entry_id: ids.last }
      review = matter.reviews.lock.find_by(key)
      if review
        stale! unless (review.model_evidence || review.reason.start_with?(DuplicateSuggestions::PREFIX)) && review.status != "pending"
        if label != review.feedback
          raise LedgerError.new("review_conflict", "Feedback was already recorded for this decision.", 409)
        end
      else
        pair = matter.time_entries.where(id: ids).order(:id).includes(:reservation).to_a
        raise ActiveRecord::RecordNotFound unless pair.size == 2
        stale! if matter.reviews.pending.exists? || pair.any? { |entry| !entry.included || entry.reservation }
        candidate = DuplicateSuggestions.compare(*pair)
        stale! unless candidate
        review = matter.reviews.create!(**key, workspace_id: actor.workspace_id, reason: candidate[:reason],
          model_evidence: candidate.fetch(:evidence), feedback: label)
      end
      resolve(actor, matter, review, data)
    end
  end

  def self.stale!
    raise LedgerError.new("stale_suggestion", "This pair is no longer available. Reload the draft.", 409)
  end

  def self.resolve(actor, matter, review, data)
    action = data[:decision]
    reason = Submission.text(data[:reason], "reason").strip
    unless %w[exclude keep_both].include?(action)
      raise LedgerError.new("invalid_decision", "Choose keep_both or exclude.")
    end
    target = Submission.identifier(data[:target_entry_id]) if action == "exclude"
    if (target && !review.pair.include?(target)) || (action == "keep_both" && !data[:target_entry_id].nil?)
      raise LedgerError.new("invalid_target", "Only exclude an entry from this pair.")
    end

    if review.status == "pending"
      apply(actor, matter, review, action, reason, target)
    elsif [review.status, review.target_entry_id, review.decision_reason, review.reviewer_id] !=
        [action, target, reason, actor.id]
      raise LedgerError.new("review_conflict", "This review has already been closed. Refresh the draft.", 409)
    end
    review
  end

  def self.apply(actor, matter, review, action, reason, target)
    if target && matter.time_entries.find(target).reservation
      raise LedgerError.new("reserved_entry", "This entry is reserved for an invoice. Review the new line instead.", 409)
    end
    before = matter.total_cents
    now = Time.current
    review.update!(status: action, target_entry_id: target, reviewer: actor, decided_at: now, decision_reason: reason)
    superseded = []
    if target
      matter.time_entries.find(target).update!(included: false)
      pending = matter.reviews.pending
      siblings = pending.where(first_entry_id: target).or(pending.where(second_entry_id: target))
      superseded = siblings.ids
      siblings.update_all(status: "superseded", updated_at: now, decided_at: now) if superseded.any?
    end
    AuditEvent.create!(actor: actor, workspace_id: actor.workspace_id, matter: matter,
      review: review, time_entry_id: target, event_type: action, related_review_ids: superseded,
      before_cents: before, after_cents: matter.total_cents, reason: reason)
  end

  private_class_method :apply, :resolve, :stale!
end
