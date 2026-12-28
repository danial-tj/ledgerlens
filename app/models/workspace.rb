class Workspace < ApplicationRecord
  has_many :memberships
  has_many :matters
  has_many :time_entries
  has_many :reviews
end
