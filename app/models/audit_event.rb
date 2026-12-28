class AuditEvent < ApplicationRecord
  belongs_to :workspace
  belongs_to :matter
  belongs_to :actor, class_name: "Membership"
  belongs_to :time_entry, optional: true
  belongs_to :review, optional: true

  def snapshot
    { id: id, event_type: event_type, actor: actor.name, actor_id: actor_id,
      time_entry_id: time_entry_id, review_id: review_id, related_review_ids: related_review_ids,
      reason: reason, review_reason: review&.reason, before_cents: before_cents, after_cents: after_cents, at: created_at.iso8601(6) }
  end
end
