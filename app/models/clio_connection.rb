class ClioConnection < ApplicationRecord
  belongs_to :workspace
  belongs_to :reviewer, class_name: "Membership"
  self.filter_attributes += [:credentials, :hook_secret, :callback_key]
  attr_readonly :workspace_id, :reviewer_id, :region, :mapping

  def activity_source
    "clio/#{mapping}"
  end

  def tokens
    read_secret(:credentials)
  end

  def store_tokens!(json)
    old_refresh = tokens&.fetch("refresh_token", nil) unless json["refresh_token"].present?
    fields = { "access_token" => json["access_token"], "refresh_token" => json["refresh_token"].presence || old_refresh,
      "expires_at" => Time.current.to_i + json["expires_in"].to_i }
    unless fields["access_token"].present? && fields["refresh_token"].present? && json["expires_in"].to_i.positive?
      raise Clio::Error, "Clio did not return a complete token response."
    end
    update!(credentials: seal(:credentials, fields))
  end

  def seal(name, value)
    encryptor.encrypt_and_sign(value, purpose: "#{workspace_id}/#{mapping}/#{name}")
  end

  def read_secret(name)
    return if self[name].blank?
    encryptor.decrypt_and_verify(self[name], purpose: "#{workspace_id}/#{mapping}/#{name}") ||
      raise(Clio::Error, "Clio authorization needs to be renewed.")
  rescue ActiveSupport::MessageEncryptor::InvalidMessage
    raise Clio::Error, "Clio authorization needs to be renewed."
  end

  private

  def encryptor
    key = Rails.application.key_generator.generate_key("ledgerlens.clio.v1", 32)
    ActiveSupport::MessageEncryptor.new(key, cipher: "aes-256-gcm", serializer: JSON)
  end
end
