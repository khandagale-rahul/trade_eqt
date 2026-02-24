# Provides a context-aware logger for service objects.
# Returns the calling job's logger when invoked from a Sidekiq job,
# or Rails.logger otherwise.
module Loggable
  def logger
    Thread.current[:job_logger] || Rails.logger
  end
end
