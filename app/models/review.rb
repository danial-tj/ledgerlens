class Review < ApplicationRecord
  belongs_to :workspace
  belongs_to :matter
  belongs_to :first_entry, class_name: "TimeEntry"
  belongs_to :second_entry, class_name: "TimeEntry"
  belongs_to :target_entry, class_name: "TimeEntry", optional: true
  belongs_to :reviewer, class_name: "Membership", optional: true
  scope :pending, -> { where(status: "pending") }

  def pair
    [first_entry_id, second_entry_id]
  end

  def snapshot
    { id: id, entry_ids: pair, reason: reason, status: status, target_entry_id: target_entry_id,
      reviewer_id: reviewer_id, decision_reason: decision_reason, decided_at: decided_at&.iso8601(6) }
      .merge(model_evidence ? { feedback: feedback, model_version: model_evidence["version"] } : {})
  end
end
