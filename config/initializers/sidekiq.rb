require "sidekiq"
require "sidekiq-cron"
require "sidekiq-unique-jobs"
require Rails.root.join("app/sidekiq/middleware/job_logger_middleware").to_s
require Rails.root.join("app/sidekiq/middleware/exception_logger_middleware").to_s

# Configure SidekiqUniqueJobs
SidekiqUniqueJobs.configure do |config|
  config.enabled = true
  config.debug_lua = false
  config.lock_ttl = 1800 # 30 minutes default TTL for locks
  config.max_history = 1000
end

Sidekiq.configure_server do |config|
  config.redis = {
    url: ENV.fetch("SIDEKIQ_REDIS_URL", "redis://localhost:6379/1"),
    reconnect_attempts: 3
  }

  # Load sidekiq-cron schedule
  schedule_file = "config/schedule.yml"
  if File.exist?(schedule_file)
    Sidekiq::Cron::Job.load_from_hash YAML.load_file(schedule_file)
  end

  config.client_middleware do |chain|
    chain.add SidekiqUniqueJobs::Middleware::Client
  end

  config.server_middleware do |chain|
    chain.add SidekiqUniqueJobs::Middleware::Server
    chain.add Middleware::ExceptionLoggerMiddleware
    chain.add Middleware::JobLoggerMiddleware
  end

  # Add on_server_init callback for unique jobs
  SidekiqUniqueJobs::Server.configure(config)
end

Sidekiq.configure_client do |config|
  config.redis = {
    url: ENV.fetch("SIDEKIQ_REDIS_URL", "redis://localhost:6379/1"),
    reconnect_attempts: 3
  }

  config.client_middleware do |chain|
    chain.add SidekiqUniqueJobs::Middleware::Client
  end
end
