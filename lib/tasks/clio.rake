namespace :clio do
  desc "Process pending Clio notifications and scheduled reconciliation once"
  task tick: :environment do
    Clio::Maintenance.run
  end

  desc "Check for activity changes every minute while running locally"
  task watch: :environment do
    abort "Configure the Clio developer application first." unless Rails.env.local? && Clio::Settings.new.configured?
    loop do
      Clio::Maintenance.run
      sleep 60
    end
  end
end
