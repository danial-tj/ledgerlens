class Api::V1::DecisionsController < Api::V1::BaseController
  def create
    review = DecideReview.call(@actor, params[:id], params)
    render json: review.snapshot
  end

  def suggested
    render json: DecideReview.suggested(@actor, params).snapshot
  end
end
