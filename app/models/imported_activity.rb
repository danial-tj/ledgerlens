class ImportedActivity < ApplicationRecord
  belongs_to :workspace
  belongs_to :matter
  belongs_to :timekeeper, class_name: "Membership"
  belongs_to :imported_by, class_name: "Membership"
  belongs_to :time_entry, optional: true
  attr_readonly :workspace_id, :matter_id, :external_id, :source, :original, :timekeeper_id, :time_entry_id

  def changed_at_source?
    original != latest
  end
end
