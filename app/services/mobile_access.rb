class MobileAccess
  PURPOSE = "local_capture_v1"

  def self.issue(actor)
    LedgerError.require_role!(Rails.env.local? && actor.timekeeper? &&
      DemoScenario::IDENTITIES.include?(actor.demo_key))
    Rails.application.message_verifier(:capture).generate(
      [actor.id, actor.workspace_id], expires_in: 24.hours, purpose: PURPOSE
    )
  end

  def self.verify(header)
    token = header.to_s[/\ABearer ([^\s]+)\z/, 1]
    ids = Rails.application.message_verifier(:capture).verified(token, purpose: PURPOSE) if Rails.env.local? && token
    actor = Membership.find_by(id: ids[0], workspace_id: ids[1], role: "timekeeper",
      demo_key: DemoScenario::IDENTITIES) if ids
    raise LedgerError.new("invalid_token", "Pair the device again.", 401) unless actor
    actor
  end
end
