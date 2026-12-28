class Api::V1::DraftsController < Api::V1::BaseController
  def show
    render json: Draft.read(@actor, params[:id])
  end
end
