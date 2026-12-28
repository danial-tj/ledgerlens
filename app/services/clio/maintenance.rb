module Clio
  class Maintenance
    def self.run(client: Client.new)
      return unless client.settings.configured?
      ClioConnection.find_each do |connection|
        next unless Settings.authorized?(connection.reviewer)
        next if connection.last_error && connection.next_sync_at&.future?
        begin
          if connection.requested_at || !connection.next_sync_at&.future?
            Reconcile.call(connection, client: client)
          end
          Subscription.maintain!(connection, client: client)
        rescue Error => e
          connection.update!(last_error: e.message, next_sync_at: 15.minutes.from_now)
          Rails.logger.warn("Clio sync deferred for workspace #{connection.workspace_id}")
        end
      end
    end
  end
end
