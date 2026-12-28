require "time"

class Submission
  UUID = /\A[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\z/i
  TIMESTAMP = /\A(\d{4})-(\d{2})-(\d{2})T(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d(?:Z|[+-](?:[01]\d|2[0-3]):[0-5]\d)\z/

  def self.identifier(value)
    return value if value.is_a?(Integer) && value.between?(1, 2**63 - 1)
    return value.to_i if value.is_a?(String) && /\A[1-9]\d{0,18}\z/.match?(value) && value.to_i < 2**63

    raise LedgerError.new("invalid_id", "A valid record ID is required.")
  end

  def self.text(value, field)
    unless value.is_a?(String) && value.present? && value.length <= 500
      raise LedgerError.new("invalid_#{field}", "Enter a #{field} of up to 500 characters.")
    end
    value
  end

  def self.timestamp(value)
    parts = value.is_a?(String) && TIMESTAMP.match(value)
    if parts && Date.valid_date?(*parts.captures.map(&:to_i))
      time = Time.iso8601(value).utc
      return time if time.year.between?(1000, 9999)
    end
    raise LedgerError.new("invalid_timestamp", "Use whole seconds and include a UTC offset.")
  end

  def self.entry(data)
    uuid = data[:client_entry_id]
    unless uuid.is_a?(String) && UUID.match?(uuid)
      raise LedgerError.new("invalid_uuid", "A client UUID is required.")
    end
    start_time = timestamp(data[:started_at])
    end_time = timestamp(data[:ended_at])
    raise LedgerError.new("invalid_duration", "End time must follow start time.") unless end_time > start_time

    { client_entry_id: uuid.downcase, matter_id: identifier(data[:matter_id]),
      started_at: start_time, ended_at: end_time, note: text(data[:note], "note") }
  end
end
