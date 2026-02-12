# frozen_string_literal: true

# Provides logging functionality for bin services (zerodha_ws, tick_stream_consumer, etc.)
#
# Usage:
#   class MyService
#     include ServiceLoggable
#
#     def initialize
#       @service_name = "my_service"
#     end
#
#     def run
#       service_logger.info "Starting service"
#       # ... work ...
#       service_logger.info "Completed"
#     rescue => e
#       log_service_error(e)
#       raise
#     end
#   end
module ServiceLoggable
  extend ActiveSupport::Concern

  LOG_DIR = Rails.root.join("log", "services")

  class_methods do
    # Returns a thread-safe logger instance for this service class
    # Automatically creates log directory and file if needed
    def service_logger(service_name = nil)
      @service_logger ||= {}
      name = service_name || default_service_name

      @service_logger[name] ||= begin
        log_file_path = service_log_file_path(name)
        FileUtils.mkdir_p(File.dirname(log_file_path))

        logger = Logger.new(log_file_path)
        logger.formatter = ServiceLogFormatter.new(name)
        logger
      end
    end

    # Returns the file path for this service's log file
    def service_log_file_path(service_name = nil)
      name = service_name || default_service_name
      LOG_DIR.join("#{name}.log").to_s
    end

    # Returns a human-readable service name
    def default_service_name
      name.underscore.gsub("::", "_").gsub("_service", "")
    end

    # Returns a human-readable service name for display
    def service_display_name(service_name = nil)
      name = service_name || default_service_name
      name.titleize
    end
  end

  # Instance methods

  # Instance method that delegates to class method for convenience
  def service_logger
    self.class.service_logger(@service_name || self.class.default_service_name)
  end

  # Custom log formatter for service logs
  class ServiceLogFormatter < Logger::Formatter
    def initialize(service_name)
      @service_name = service_name
    end

    def call(severity, timestamp, progname, msg)
      formatted_timestamp = timestamp.in_time_zone.strftime("%Y-%m-%d %H:%M:%S")
      display_name = @service_name.titleize

      # Handle both string messages and structured data
      message = case msg
      when Hash
                  format_structured_message(msg)
      when String
                  msg
      else
                  msg.inspect
      end

      "[#{formatted_timestamp}] [#{display_name}] [#{severity}] #{message}\n"
    end

    private

    def format_structured_message(data)
      message_parts = []

      # Extract PID if present
      if data[:pid]
        message_parts << "[PID:#{data[:pid]}]"
      end

      # Extract main message if present
      if data[:message]
        message_parts << data[:message]
      end

      # Format remaining key-value pairs
      other_data = data.except(:pid, :message)
      if other_data.any?
        formatted_pairs = other_data.map { |k, v| "#{k}=#{v}" }.join(" ")
        message_parts << "| #{formatted_pairs}" if formatted_pairs.present?
      end

      message_parts.join(" ")
    end
  end

  # Helper method to log service start
  def log_service_start(**args)
    log_data = { message: "Starting service", pid: Process.pid }.merge(args)
    service_logger.info log_data
  end

  # Helper method to log service stop
  def log_service_stop(start_time: nil, **additional_data)
    log_data = { message: "Service stopped", pid: Process.pid }

    if start_time
      duration = Time.zone.now - start_time
      log_data[:uptime] = "#{duration.round(2)}s"
    end

    log_data.merge!(additional_data)
    service_logger.info log_data
  end

  # Helper method to log service errors with backtrace
  def log_service_error(error, **additional_data)
    log_data = {
      message: "Service error",
      pid: Process.pid,
      error: error.message,
      error_class: error.class.name
    }.merge(additional_data)

    # Include first 5 lines of backtrace
    if error.backtrace
      log_data[:backtrace] = error.backtrace.first(5).join(" | ")
    end

    service_logger.error log_data
  end

  # Helper method for generic info logging with PID
  def log_info(message, **additional_data)
    log_data = { message: message, pid: Process.pid }.merge(additional_data)
    service_logger.info log_data
  end

  # Helper method for generic warn logging with PID
  def log_warn(message, **additional_data)
    log_data = { message: message, pid: Process.pid }.merge(additional_data)
    service_logger.warn log_data
  end

  # Helper method for generic error logging with PID
  def log_error(message, **additional_data)
    log_data = { message: message, pid: Process.pid }.merge(additional_data)
    service_logger.error log_data
  end

  # Helper method for generic debug logging with PID
  def log_debug(message, **additional_data)
    log_data = { message: message, pid: Process.pid }.merge(additional_data)
    service_logger.debug log_data
  end
end
