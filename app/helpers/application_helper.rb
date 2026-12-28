module ApplicationHelper
  def icon(key, size = 18)
    tag.svg(width: size, height: size, viewBox: "0 0 24 24", fill: "none", stroke: "currentColor",
      "stroke-width": 1.65, "stroke-linecap": "round", "stroke-linejoin": "round", "aria-hidden": true) do
      tag.use(href: "#icon-#{key}")
    end
  end

  def money(cents)
    number_to_currency(BigDecimal(cents.to_s) / 100)
  end

  def elapsed(seconds)
    hours, rest = seconds.divmod(3600)
    minutes, seconds = rest.divmod(60)
    pieces = []
    pieces << "#{hours} hr" if hours.positive?
    pieces << "#{minutes} min" if minutes.positive? || (hours.zero? && seconds.zero?)
    pieces << "#{seconds} sec" if seconds.positive?
    pieces.join(" ")
  end

  def clio_summary(records)
    count = pluralize(records.size, "time entry")
    return count if records.empty?
    durations = records.map { |row| row.latest["seconds"] }
    return "#{count} · Total unavailable because Clio hid a duration" if durations.include?(nil)
    "#{count} · #{elapsed(durations.sum)}"
  end

  def interval(row)
    tag.span("#{row[:started_at][11, 5]} – #{row[:ended_at][11, 5]} UTC",
      data: { from: row[:started_at], to: row[:ended_at] })
  end

  def initials(person)
    person.name.split.map(&:first).join
  end

  def audit_title(event)
    entry = @draft[:entries].find { |row| row[:id] == event[:time_entry_id] }
    case event[:event_type]
    when "entry_created"
      "Recorded #{entry[:label].sub("Entry", "entry")}#{' and opened a review' if event[:related_review_ids].any?}"
    when "exclude"
      "Excluded #{entry[:label].sub("Entry", "entry")}"
    when "keep_both"
      "Kept both entries"
    end
  end
end
