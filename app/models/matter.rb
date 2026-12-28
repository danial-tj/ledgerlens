class Matter < ApplicationRecord
  belongs_to :workspace
  has_many :time_entries
  has_many :reviews
  has_many :audit_events
  has_many :invoices

  def total_cents
    time_entries.where(included: true).sum(:amount_cents).to_i
  end
end
