class Membership < ApplicationRecord
  belongs_to :workspace
  enum :role, { timekeeper: "timekeeper", reviewer: "reviewer" }, validate: true
end
