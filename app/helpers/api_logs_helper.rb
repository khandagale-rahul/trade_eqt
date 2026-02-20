# frozen_string_literal: true

module ApiLogsHelper
  def log_level_row_class(level)
    case level
    when "error" then "table-danger"
    when "warn" then "table-warning"
    end
  end

  def level_badge_class(level)
    case level
    when "error" then "bg-danger"
    when "warn" then "bg-warning text-dark"
    when "info" then "bg-success"
    else "bg-secondary"
    end
  end

  def status_badge_class(status)
    case status
    when 200..299 then "bg-success"
    when 400..499 then "bg-warning text-dark"
    when 500..599 then "bg-danger"
    else "bg-secondary"
    end
  end
end
