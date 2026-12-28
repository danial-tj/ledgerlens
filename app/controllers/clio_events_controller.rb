class ClioEventsController < ActionController::API
  def create
    connection = ClioConnection.find_by!(callback_key: params.fetch(:callback_key))
    return head :forbidden unless Clio::Settings.authorized?(connection.reviewer)
    body = request.raw_post
    return head :payload_too_large if body.bytesize > 256.kilobytes
    secret = request.headers["X-Hook-Secret"]
    if secret.present?
      return head :forbidden unless Clio::Subscription.challenge!(connection, secret, body)
      response.set_header("X-Hook-Secret", secret)
    elsif !Clio::Subscription.receive!(connection, request.headers["X-Hook-Signature"], body)
      return head :forbidden
    end
    head :ok
  rescue ActiveRecord::RecordNotFound, Clio::Error, JSON::ParserError, TypeError
    head :forbidden
  end
end
