class TimeEntry < ApplicationRecord
  belongs_to :workspace
  belongs_to :matter
  belongs_to :timekeeper, class_name: "Membership"
  has_one :reservation
  has_one :imported_activity
  attr_readonly :workspace_id, :timekeeper_id, :matter_id, :client_entry_id, :note,
    :started_at, :ended_at, :hourly_rate_cents, :amount_cents, :sample_key

  def self.line_amount(rate, seconds)
    # For positive integers adding half the divisor rounds exact ties up.
    (rate * seconds + 1800).div(3600)
  end

  def duration_seconds
    ended_at.to_i - started_at.to_i
  end

  def label
    sample_key ? "Entry #{sample_key}" : "Entry ##{id}"
  end

  def snapshot
    attributes.slice("id", "client_entry_id", "matter_id", "included", "amount_cents",
      "note", "hourly_rate_cents", "timekeeper_id", "lock_version").symbolize_keys.merge(
      started_at: started_at.iso8601, ended_at: ended_at.iso8601,
      timekeeper: timekeeper.name, duration_seconds: duration_seconds, label: label, sample_key: sample_key
    )
  end
end
