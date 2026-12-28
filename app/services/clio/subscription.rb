module Clio
  class Subscription
    def self.maintain!(connection, client: Client.new)
      client.settings.check!(connection)
      return if client.settings.hook_origin.blank?
      expiry = 28.days.from_now
      if !connection.webhook_id || !connection.hook_expires_at || connection.hook_expires_at.past?
        key = SecureRandom.hex(32)
        url = client.settings.webhook_url(key)
        connection.update!(callback_key: key, hook_secret: nil, webhook_id: nil, hook_expires_at: nil)
        response = client.subscribe(connection, url, expiry)
      else
        return if connection.hook_expires_at > 3.days.from_now
        response = client.renew(connection, expiry)
      end
      id = response.dig("data", "id")
      raise Error, "Invalid webhook identifier." unless id.is_a?(Integer) && id.positive?
      connection.with_lock do
        if connection.webhook_id && connection.webhook_id != id
          raise Error, "Unexpected webhook registration."
        end
        connection.update!(webhook_id: id, hook_expires_at: Time.iso8601(response.dig("data", "expires_at")))
      end
    rescue ArgumentError, TypeError
      raise Error, "Missing webhook expiry."
    end

    def self.challenge!(connection, secret, body)
      payload = JSON.parse(body)
      return false unless payload.is_a?(Hash) && payload["data"].is_a?(Hash)
      id = payload.dig("data", "webhook_id")
      return false unless id.is_a?(Integer) && id.positive? && secret.present? && secret.bytesize <= 512
      connection.with_lock do
        return false if connection.webhook_id && connection.webhook_id != id
        if connection.hook_secret
          return ActiveSupport::SecurityUtils.secure_compare(connection.read_secret(:hook_secret), secret)
        end
        connection.update!(webhook_id: id, hook_secret: connection.seal(:hook_secret, secret))
      end
    end

    def self.receive!(connection, signature, body)
      return false if connection.hook_secret.blank? || !connection.hook_expires_at&.future?
      expected = OpenSSL::HMAC.hexdigest("SHA256", connection.read_secret(:hook_secret), body)
      return false unless ActiveSupport::SecurityUtils.secure_compare(expected, signature.to_s)
      payload = JSON.parse(body)
      return false unless payload.is_a?(Hash) && payload["meta"].is_a?(Hash)
      return false unless payload.dig("meta", "webhook_id") == connection.webhook_id &&
        %w[created updated deleted].include?(payload.dig("meta", "event"))
      # A signed notice is a hint. Re-read the authoritative activity list;
      # an old or repeated delivery cannot overwrite any activity directly.
      ClioConnection.where(id: connection.id).update_all(requested_at: Time.current)
      true
    end
  end
end
