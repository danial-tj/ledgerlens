ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require "minitest/mock"

module LedgerSetup
  def setup_ledger
    @matter, @other = DemoScenario.seed!(preview: false)
    @writer = Membership.find_by!(demo_key: "harbour-timekeeper")
    @reviewer = Membership.find_by!(demo_key: "harbour-reviewer")
    @a, @b, @c = DemoScenario.payloads(@matter).values
  end

  def add(data, actor = @writer)
    RecordTime.call(actor, data)
  end

  def exclude(target, reason = "Repeated recording")
    { decision: "exclude", target_entry_id: target, reason: reason }
  end
end

class ActiveSupport::TestCase
  include LedgerSetup
end
