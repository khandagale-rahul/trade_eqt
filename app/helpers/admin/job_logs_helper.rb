# frozen_string_literal: true

module Admin
  module JobLogsHelper
    # Determine CSS class for log line based on severity
    def log_line_class(line)
      return "error" if line.include?("[ERROR]")
      return "warn" if line.include?("[WARN]")
      return "info" if line.include?("[INFO]")
      return "debug" if line.include?("[DEBUG]")

      ""
    end
  end
end
