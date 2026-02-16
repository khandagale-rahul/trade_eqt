# frozen_string_literal: true

# Provides per-job logging functionality for Sidekiq jobs
#
# Usage:
#   class MyJob
#     include Sidekiq::Job
#     include JobLoggable
#
#     def perform(arg1)
#       job_logger.info "Starting job", arg1: arg1, jid: jid
#       # ... work ...
#       job_logger.info "Completed"
#     rescue => e
#       job_logger.error "Failed", error: e.message
#       raise
#     end
#   end
module JobLoggable
  extend ActiveSupport::Concern

  class_methods do
    # Returns a thread-safe logger instance for this job class
    # Automatically creates log directory and file if needed
    def job_logger
      @job_logger ||= begin
        log_file_path = job_log_file_path
        FileUtils.mkdir_p(File.dirname(log_file_path))

        logger = Logger.new(log_file_path)
        logger.formatter = JobLogFormatter.new(self)
        logger
      end
    end

    # Returns the file path for this job's log file
    # Examples:
    #   MarketData::DailyInstrumentDetailImportJob -> log/sidekiq/daily_instrument_detail_import_job.log
    #   Strategies::ScanEntryRuleJob -> log/sidekiq/strategies/scan_entry_rule_job.log
    def job_log_file_path
      base_path = Rails.root.join("log", "sidekiq")
      job_name = name.underscore.gsub("::", "/")
      base_path.join("#{job_name}.log").to_s
    end

    # Returns a human-readable job name for logging
    def job_display_name
      name.demodulize
    end
  end

  # Instance method that delegates to class method for convenience
  def job_logger
    self.class.job_logger
  end

  # Custom log formatter for job logs
  class JobLogFormatter < Logger::Formatter
    def initialize(job_class)
      @job_class = job_class
    end

    def call(severity, timestamp, progname, msg)
      formatted_timestamp = timestamp.in_time_zone.strftime("%Y-%m-%d %H:%M:%S")
      job_name = @job_class.job_display_name

      # Handle both string messages and structured data
      message = case msg
      when Hash
                  format_structured_message(msg)
      when String
                  msg
      else
                  msg.inspect
      end

      "[#{formatted_timestamp}] [#{job_name}] [#{severity}] #{message}\n"
    end

    private

    def format_structured_message(data)
      message_parts = []

      # Extract JID if present
      if data[:jid]
        message_parts << "[JID:#{data[:jid]}]"
      end

      # Extract main message if present
      if data[:message]
        message_parts << data[:message]
      end

      # Format remaining key-value pairs
      other_data = data.except(:jid, :message)
      if other_data.any?
        formatted_pairs = other_data.map { |k, v| "#{k}=#{v}" }.join(" ")
        message_parts << "| #{formatted_pairs}" if formatted_pairs.present?
      end

      message_parts.join(" ")
    end
  end

  # Helper method to log job start with arguments
  def log_job_start(**args)
    log_data = { message: "Starting job", jid: jid }.merge(args)
    job_logger.info log_data
  end

  # Helper method to log job completion with duration
  def log_job_end(start_time: nil, **additional_data)
    log_data = { message: "Completed job", jid: jid }

    if start_time
      duration = Time.zone.now - start_time
      log_data[:duration] = "#{duration.round(2)}s"
    end

    log_data.merge!(additional_data)
    job_logger.info log_data
  end

  # Helper method to log job errors with backtrace
  def log_job_error(error, **additional_data)
    log_data = {
      message: "Job failed",
      jid: jid,
      error: error.message,
      error_class: error.class.name
    }.merge(additional_data)

    # Include first 5 lines of backtrace
    if error.backtrace
      log_data[:backtrace] = error.backtrace.first(5).join(" | ")
    end

    job_logger.error log_data
  end
end
