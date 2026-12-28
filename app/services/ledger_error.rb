class LedgerError < StandardError
  attr_reader :code, :status

  def initialize(code, message, status = 422)
    super(message)
    @code, @status = code, status
  end

  def self.require_role!(allowed)
    raise new("forbidden", "Switch to the required role to continue.", 403) unless allowed
  end
end
