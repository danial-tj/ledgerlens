class Invoice < ApplicationRecord
  belongs_to :matter
  belongs_to :reviewer, class_name: "Membership"
  has_many :reservations
  has_many :invoice_exports
  attr_readonly :snapshot, :matter_id, :reviewer_id

  def self.available(matter)
    matter.time_entries.where(included: true).where.missing(:reservation).order(:id)
  end

  def schedule!
    invoice_exports.create!(version: lock_version + 1, memo: memo)
  end
end
