# frozen_string_literal: true

# Ensure service log directory exists on application startup
Rails.application.config.after_initialize do
  service_log_dir = Rails.root.join("log", "services")
  FileUtils.mkdir_p(service_log_dir) unless Dir.exist?(service_log_dir)
end
