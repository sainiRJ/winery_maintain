# Schedule configuration for background jobs
# This file is used by the 'whenever' gem to generate cron jobs

# Set environment - will be overridden by --set environment=production
set :environment, ENV["RAILS_ENV"] || "development"

every 1.day, at: "01:00 am" do
  runner "CleanupExpiredDraftsJob.perform_now"
end
