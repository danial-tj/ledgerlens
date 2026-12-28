class Api::V1::BaseController < ApplicationController
  # A bearer request never falls back to a browser cookie, even if verification fails.
  skip_before_action :verify_authenticity_token, if: :bearer_request?

  private

  def bearer_request?
    request.authorization.present?
  end

  def load_actor
    return super unless bearer_request?
    @actor = MobileAccess.verify(request.authorization)
  end
end
