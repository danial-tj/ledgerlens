require "net/http"

module Clio
  class Client
    ACTIVITIES = "/api/v4/activities.json"
    FIELDS = "id,type,date,quantity,quantity_redacted,note,matter{id},user{id},updated_at"
    MAX_PAGES = 100
    attr_reader :settings

    def initialize(settings = Settings.new, transport: nil)
      @settings = settings
      @transport = transport || method(:request)
    end

    def authorize_url(state)
      params = { response_type: "code", client_id: settings.client_id, redirect_uri: settings.callback,
        state: state, redirect_on_decline: "true" }
      "#{settings.origin}/oauth/authorize?#{URI.encode_www_form(params)}"
    end

    def exchange(code)
      token(grant_type: "authorization_code", code: code, redirect_uri: settings.callback)
    end

    def activities(connection)
      params = { type: "TimeEntry", matter_id: settings.matter, user_id: settings.staff,
        fields: FIELDS, order: "id(asc)", limit: 200 }
      uri = URI("#{settings.origin}#{ACTIVITIES}?#{URI.encode_www_form(params)}")
      visited = Set.new
      rows = []
      while uri
        unless uri.is_a?(URI::HTTPS) && uri.host == URI(settings.origin).host && uri.port == 443 &&
            !uri.userinfo && !uri.fragment && [ACTIVITIES, ACTIVITIES.delete_suffix(".json")].include?(uri.path)
          raise Error, "Clio returned an unexpected pagination URL."
        end
        raise Error, "Clio pagination repeated or exceeded 100 pages." unless visited.size < MAX_PAGES && visited.add?(uri.to_s)
        page = api(connection, Net::HTTP::Get, uri)
        raise Error, "Incomplete Clio response." unless page["data"].is_a?(Array)
        rows.concat(page["data"])
        meta = page.fetch("meta", {})
        paging = meta.fetch("paging", {}) if meta.is_a?(Hash)
        unless meta.is_a?(Hash) && paging.is_a?(Hash) && (paging["next"].nil? || paging["next"].is_a?(String))
          raise Error, "Clio returned invalid pagination data."
        end
        uri = paging["next"] ? URI.parse(paging["next"]) : nil
      end
      rows
    rescue URI::InvalidURIError, TypeError
      raise Error, "Clio returned invalid pagination data."
    end

    def subscribe(connection, url, expiry)
      api(connection, Net::HTTP::Post, URI("#{settings.origin}/api/v4/webhooks.json?fields=id,expires_at"),
        model: "activity", events: %w[created updated deleted], fields: "id", url: url, expires_at: expiry.iso8601)
    end

    def renew(connection, expiry)
      uri = URI("#{settings.origin}/api/v4/webhooks/#{connection.webhook_id}.json?fields=id,expires_at")
      api(connection, Net::HTTP::Patch, uri, expires_at: expiry.iso8601)
    end

    private

    def token(fields)
      uri = URI("#{settings.origin}/oauth/token")
      req = Net::HTTP::Post.new(uri)
      req.set_form_data(fields.merge(client_id: settings.client_id, client_secret: settings.secret))
      transmit(uri, req)
    end

    def api(connection, method, uri, data = nil)
      settings.check!(connection)
      access = access_token(connection)
      2.times do |attempt|
        req = method.new(uri)
        req["Authorization"] = "Bearer #{access}"
        if data
          req["Content-Type"] = "application/json"
          req.body = JSON.generate(data: data)
        end
        begin
          return transmit(uri, req)
        rescue Unauthorized
          raise Error, "Clio authorization expired. Reconnect to continue." if attempt == 1
          access = access_token(connection, rejected: access)
        end
      end
    end

    def access_token(connection, rejected: nil)
      connection.with_lock do
        credentials = connection.tokens || raise(Error, "Connect Clio first.")
        if credentials["expires_at"] < Time.current.to_i + 60 || credentials["access_token"] == rejected
          connection.store_tokens!(token(grant_type: "refresh_token", refresh_token: credentials.fetch("refresh_token")))
        end
        connection.tokens.fetch("access_token")
      end
    end

    class Unauthorized < Error; end

    def transmit(uri, req)
      req["Accept"] = "application/json"
      code, body = @transport.call(uri, req)
      case code
      when 401 then raise Unauthorized, "Clio rejected authorization. Reconnect to continue."
      when 429 then raise Error, "Clio rate limit reached. Try again later."
      when 200..299
        result = JSON.parse(body)
        raise Error, "Unexpected Clio response." unless result.is_a?(Hash)
        result
      else raise Error, "Clio returned HTTP #{code}. Check the account, region and permissions."
      end
    rescue JSON::ParserError, EOFError, IOError, Timeout::Error, SystemCallError, SocketError, OpenSSL::SSL::SSLError
      raise Error, "Clio is unavailable. The last successful import is unchanged."
    end

    def request(uri, req)
      result = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 6, read_timeout: 15, write_timeout: 10) do |http|
        http.request(req)
      end
      [result.code.to_i, result.body]
    end
  end
end
