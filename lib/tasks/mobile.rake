namespace :mobile do
  desc "Prepare a separate fictional matter for a native offline walkthrough"
  task demo: :environment do
    raise "Local demos only" unless Rails.env.local?
    workspace = Workspace.find_by!(slug: "harbour")
    matter = DemoScenario.matter(workspace, "MAT-1045", "Westhaven", "Service agreement")
    puts "#{matter.reference} · #{matter.client} · #{matter.time_entries.count} entries · #{matter.total_cents} cents"
  end

  desc "Check the native walkthrough against the server entry and creation event"
  task verify_demo: :environment do
    raise "Local demos only" unless Rails.env.local?
    matter = Workspace.find_by!(slug: "harbour").matters.find_by!(reference: "MAT-1045")
    entry = matter.time_entries.find_sole_by(note: ENV.fetch("DEMO_NOTE", "Review client terms"))
    event = matter.audit_events.find_sole_by(time_entry: entry, event_type: "entry_created")
    raise "Unexpected timekeeper or event" unless entry.timekeeper.demo_key == "harbour-timekeeper" &&
      event.actor_id == entry.timekeeper_id && entry.included && entry.client_entry_id.present?
    raise "Unexpected line amount" unless entry.amount_cents == TimeEntry.line_amount(entry.hourly_rate_cents, entry.duration_seconds) &&
      event.after_cents - event.before_cents == entry.amount_cents
    puts "PASS one saved recording and one creation event for the demo note"
    puts "#{entry.duration_seconds} seconds · #{entry.amount_cents} cents · draft #{event.before_cents} → #{event.after_cents} cents"
  end

  desc "Print a one-day development pairing token for a seeded timekeeper"
  task pair: :environment do
    key = ENV.fetch("IDENTITY", "harbour-timekeeper")
    actor = Membership.find_by!(demo_key: key)
    puts MobileAccess.issue(actor)
  end
end
