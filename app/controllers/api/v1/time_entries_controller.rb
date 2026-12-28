class Api::V1::TimeEntriesController < Api::V1::BaseController
  def create
    result = RecordTime.call(@actor, params, sample_key: params[:sample_key])
    render json: result.entry.snapshot.merge(review_ids: result.review_ids), status: result.created ? 201 : 200
  end
end
