class Reservation < ApplicationRecord
  belongs_to :time_entry, optional: true
  belongs_to :invoice
end
