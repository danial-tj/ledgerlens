class ApplicationController < ActionController::Base
  protect_from_forgery with: :exception
  before_action :load_actor
  after_action :prevent_storage

  rescue_from ActiveRecord::RecordNotFound do
    render json: { error: "not_found", message: "Record not found." }, status: 404
  end

  rescue_from LedgerError do |error|
    render json: { error: error.code, message: error.message }, status: error.status
  end

  rescue_from ActionController::InvalidAuthenticityToken do
    render json: { error: "invalid_csrf", message: "Reload the page before continuing." }, status: 422
  end

  private

  def load_actor
    LedgerError.require_role!(Rails.env.local? && session[:actor_id].present?)
    @actor = Membership.where(demo_key: DemoScenario::IDENTITIES).find(session[:actor_id])
  end

  def prevent_storage
    response.headers["Cache-Control"] = "private, no-store"
  end
end
