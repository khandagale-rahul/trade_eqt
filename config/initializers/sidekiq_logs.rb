# frozen_string_literal: true

# Ensure Sidekiq job log directory exists on application startup
Rails.application.config.after_initialize do
  sidekiq_log_dir = Rails.root.join("log", "sidekiq")
  FileUtils.mkdir_p(sidekiq_log_dir) unless Dir.exist?(sidekiq_log_dir)
end
