class Api::V1::AccountsController < Api::V1::BaseController
  def show
    LedgerError.require_role!(bearer_request?)
    render json: { id: @actor.id, name: @actor.name, workspace_id: @actor.workspace_id,
      workspace: @actor.workspace.name, matters: @actor.workspace.matters.order(:reference).as_json(
        only: [:id, :name, :client, :currency]) }
  end
end
