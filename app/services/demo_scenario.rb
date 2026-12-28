class DemoScenario
  IDENTITIES = %w[harbour-timekeeper harbour-reviewer north-timekeeper north-reviewer].freeze
  IDS = { "A" => "6cf3e150-47c9-4f55-8b20-0eb75819b3e3",
          "B" => "d8b26ad8-5614-45c1-8a7f-bc06588bc7a7",
          "C" => "7259d464-bd70-4c73-a6a2-397edc45c364" }.freeze
  REFERENCE = "MAT-1042"

  def self.payloads(matter)
    IDS.to_h do |key, uuid|
      hour = key == "B" ? "11" : "09"
      [key, { matter_id: matter.id, client_entry_id: uuid, note: "Client call",
              started_at: "2027-01-12T#{hour}:00:00Z", ended_at: "2027-01-12T#{hour}:15:00Z" }]
    end
  end

  def self.verify!(actor, matter, key, payload)
    sample = payloads(matter)[key]
    unless Rails.env.local? && actor.demo_key == "harbour-timekeeper" && matter.reference == REFERENCE &&
        sample && Submission.entry(sample) == payload
      raise LedgerError.new("invalid_sample", "Only the original example can be a disposable entry.")
    end
  end

  # The one-click preview is local, retryable and never resets a draft.
  def self.load_sample!(actor)
    LedgerError.require_role!(Rails.env.local? && %w[harbour-timekeeper harbour-reviewer].include?(actor.demo_key))
    writer = actor.workspace.memberships.find_by!(demo_key: "harbour-timekeeper")
    Matter.transaction do
      matter = actor.workspace.matters.lock.find_by!(reference: REFERENCE)
      keys = matter.time_entries.pluck(:sample_key)
      if keys.empty?
        payloads(matter).each { |key, data| RecordTime.call(writer, data, sample_key: key) }
      elsif keys.compact.sort != IDS.keys.sort || keys.include?(nil)
        raise LedgerError.new("draft_changed", "This draft has changed. Reload to see the saved entries.", 409)
      end
      matter
    end
  end

  def self.shifted!(actor)
    LedgerError.require_role!(Rails.env.local? && actor.demo_key == "harbour-reviewer")
    actor.workspace.with_lock do
      sample = matter(actor.workspace, "MAT-1044", "Cedar Lane", "Lease consultation")
      writer = actor.workspace.memberships.find_by!(demo_key: "harbour-timekeeper")
      [
        ["032659a8-2768-477b-96ec-76845af9ac2a", "00", "15", "Client meeting"],
        ["c02167d9-25e9-4fc8-8f28-231194ecf270", "03", "18", "Mtg w client"]
      ].each do |uuid, start_min, end_min, note|
        RecordTime.call(writer, { matter_id: sample.id, client_entry_id: uuid, note: note,
          started_at: "2027-01-12T09:#{start_min}:00Z", ended_at: "2027-01-12T09:#{end_min}:00Z" },
          recorded_by: actor)
      end
      sample
    end
  end

  def self.restart!(actor)
    LedgerError.require_role!(Rails.env.local? && actor.demo_key == "harbour-timekeeper")
    Matter.transaction do
      matter = Matter.where(workspace_id: actor.workspace_id).lock.find_by!(reference: REFERENCE)
      samples = matter.time_entries.where(timekeeper_id: actor.id, sample_key: IDS.keys)
      ids = samples.ids
      reviews = matter.reviews
      affected = reviews.where(first_entry_id: ids).or(reviews.where(second_entry_id: ids))
      events = matter.audit_events
      events.where(time_entry_id: ids).or(events.where(review_id: affected.select(:id))).delete_all
      affected.delete_all
      samples.delete_all
      matter
    end
  end

  def self.seed!(preview: true)
    raise "Only for local development" unless Rails.env.local?

    harbour = Workspace.find_or_create_by!(slug: "harbour") { |w| w.name = "Alder Legal" }
    north = Workspace.find_or_create_by!(slug: "north") { |w| w.name = "Northline Law" }
    writer = member(harbour, "timekeeper", "Alex Morgan")
    member(harbour, "reviewer", "Maya Patel")
    member(north, "timekeeper", "Noah Park")
    member(north, "reviewer", "Sam Lee")
    other = matter(north, "MAT-2091", "Juniper Books", "Lease renewal")
    example = matter(harbour, REFERENCE, "Harbour Studio", "Contract review")
    matter(harbour, "MAT-1043", "Aster Works", "Trademark filing")
    if preview && example.previously_new_record?
      payloads(example).each { |key, data| RecordTime.call(writer, data, sample_key: key) }
    end
    [example, other]
  end

  def self.member(workspace, role, name)
    workspace.memberships.find_or_create_by!(demo_key: "#{workspace.slug}-#{role}") do |record|
      record.assign_attributes(name: name, role: role)
    end
  end

  def self.matter(workspace, reference, client, name)
    workspace.matters.find_or_create_by!(reference: reference) do |record|
      record.assign_attributes(client: client, name: name, currency: "CAD", hourly_rate_cents: 18_000)
    end
  end
end
