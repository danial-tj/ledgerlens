module Clio
  class Settings
    ORIGINS = { "US" => "https://app.clio.com", "CA" => "https://ca.app.clio.com",
      "EU" => "https://eu.app.clio.com", "AU" => "https://au.app.clio.com" }.freeze
    attr_reader :region, :client_id, :secret, :callback, :matter, :staff, :hook_origin

    def self.local_options
      path = Rails.root.join(".local/clio.json")
      return ENV unless Rails.env.development? && path.file?
      options = JSON.parse(path.read)
      options.is_a?(Hash) && options.values.all?(String) ? options.merge(ENV.to_h) : ENV
    rescue JSON::ParserError, SystemCallError
      Rails.logger.warn("Check .local/clio.json before connecting Clio.")
      ENV
    end

    def initialize(env = self.class.local_options)
      @region = env["CLIO_REGION"].to_s.upcase
      @client_id, @secret = env.values_at("CLIO_CLIENT_ID", "CLIO_CLIENT_SECRET")
      @callback = env["CLIO_REDIRECT_URI"]
      @matter, @staff = env.values_at("CLIO_MATTER_ID", "CLIO_USER_ID")
      @hook_origin = env["CLIO_WEBHOOK_ORIGIN"].to_s.delete_suffix("/")
    end

    def configured?
      return false unless ORIGINS.key?(region) && client_id.present? && secret.present?
      return false unless [matter, staff].all? { |id| /\A[1-9]\d{0,18}\z/.match?(id.to_s) }
      uri = URI.parse(callback.to_s)
      local = uri.scheme == "http" && %w[127.0.0.1 localhost].include?(uri.host)
      (local || (uri.scheme == "https" && uri.host.present?)) && uri.path == "/clio/callback" &&
        !uri.userinfo && !uri.fragment && !uri.query
    rescue URI::InvalidURIError
      false
    end

    def origin
      raise Error, "Set the Clio region, callback and developer credentials first." unless configured?
      ORIGINS.fetch(region)
    end

    def mapping
      "#{region}/#{matter}/#{staff}"
    end

    def check!(connection)
      unless configured? && connection.mapping == mapping && connection.region == region
        raise Error, "Clio settings changed. Restore the original mapping before syncing."
      end
    end

    def webhook_url(key)
      uri = URI.parse(hook_origin)
      if !uri.is_a?(URI::HTTPS) || !uri.host || uri.userinfo || uri.query || uri.fragment || uri.path.present?
        raise Error, "The webhook requires an HTTPS origin."
      end
      "#{hook_origin}/clio/events/#{key}"
    rescue URI::InvalidURIError
      raise Error, "The webhook URL is invalid."
    end

    def self.authorized?(actor)
      Rails.env.local? && actor&.reviewer? && actor.demo_key == "harbour-reviewer" && actor.workspace.slug == "harbour"
    end
  end
end
