class ClioController < ApplicationController
  before_action :require_local_reviewer
  rescue_from Clio::Error, with: :failed

  def sample
    count = Clio::Reconcile.example!(@actor)
    redirect_to imports_path, notice: "Checked #{count} simulated Clio activities. No external request was made.", status: :see_other
  end

  def authorize
    state = SecureRandom.hex(32)
    url = client.authorize_url(state)
    session[:clio_oauth] = { state: state, actor: @actor.id, mapping: client.settings.mapping, at: Time.current.to_i }
    redirect_to url, allow_other_host: true, status: :see_other
  end

  def callback
    response.set_header("Referrer-Policy", "no-referrer")
    grant = session.delete(:clio_oauth)&.with_indifferent_access
    unless grant && grant[:actor] == @actor.id && grant[:mapping] == client.settings.mapping &&
        (Time.current.to_i - grant[:at]).between?(0, 600) &&
        ActiveSupport::SecurityUtils.secure_compare(grant[:state], params[:state].to_s)
      return head :forbidden
    end
    raise Clio::Error, "Clio authorization was declined." if params[:error] || params[:code].blank?
    account = @actor.workspace
    link = ClioConnection.find_or_initialize_by(workspace: account)
    if link.new_record?
      link.assign_attributes(region: client.settings.region, reviewer: @actor, mapping: client.settings.mapping)
    end
    client.settings.check!(link)
    link.store_tokens!(client.exchange(params[:code]))
    link.update!(requested_at: Time.current)
    refresh(link)
  end

  def sync
    refresh(connection)
  end

  def disconnect
    connection.destroy!
    redirect_to imports_path, notice: "Local access removed. Imported snapshots remain. Revoke the app in Clio to end the remote grant.", status: :see_other
  end

  private

  def require_local_reviewer
    LedgerError.require_role!(Clio::Settings.authorized?(@actor))
  end

  def client
    @client ||= Clio::Client.new
  end

  def connection
    ClioConnection.find_by!(workspace: @actor.workspace, reviewer: @actor)
  end

  def refresh(link)
    Clio::Reconcile.call(link, client: client)
    Clio::Subscription.maintain!(link, client: client)
    redirect_to imports_path, notice: "Clio activities checked. Billing decisions remain local.", status: :see_other
  end

  def failed(error)
    redirect_to imports_path, alert: error.message, status: :see_other
  end
end
