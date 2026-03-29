# Configure Rack::Attack for rate limiting and request throttling
class Rack::Attack
  # Use memory store for rate limiting (switch to Redis for production if running multiple instances)
  Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new

  # Allow requests from localhost in development
  # Commented out to test throttling in development
  safelist("allow-localhost") do |req|
    (req.ip == "127.0.0.1" || req.ip == "::1") if Rails.env.development? || Rails.env.test?
  end

  # Throttle general API requests by IP
  throttle("api/ip", limit: 300, period: 5.minutes) do |req|
    req.ip
  end

  # Throttle registration requests by IP
  throttle("registrations/ip", limit: 10, period: 1.hour) do |req|
    req.ip if req.path == "/registrations" && req.post?
  end

  # Throttle resend verification requests by IP
  throttle("registrations/resend", limit: 10, period: 1.hour) do |req|
    req.ip if req.path == "/registrations/resend_verification" && req.post?
  end

  # Throttle password reset requests by email
  throttle("passwords/email", limit: 5, period: 1.hour) do |req|
    if req.path == "/passwords" && req.post?
      req.params["email"].presence
    end
  end

  # Throttle password reset token validation
  throttle("passwords/token", limit: 10, period: 10.minutes) do |req|
    req.ip if req.path.start_with?("/passwords/") && req.get?
  end

  # Throttle public screener scan (unauthenticated, stricter)
  throttle("public_screener/scan", limit: 5, period: 1.minute) do |req|
    req.ip if req.path == "/explore_screener" && req.post?
  end

  # Throttle public screener validate_rule (parse-only but still CPU-bound)
  throttle("public_screener/validate_rule", limit: 20, period: 1.minute) do |req|
    req.ip if req.path == "/explore_screener/validate_rule" && req.post?
  end

  # Throttle screener scan operations (expensive)
  throttle("screener/scan", limit: 10, period: 1.hour) do |req|
    if req.path =~ /\/screeners\/\d+\/scan/ && req.get?
      req.cookies["session_id"] || req.ip
    end
  end

  # Throttle strategy deployment
  throttle("strategy/deploy", limit: 20, period: 1.hour) do |req|
    if req.path =~ /\/strategies\/\d+\/deploy/ && req.patch?
      req.cookies["session_id"] || req.ip
    end
  end

  # Throttle OAuth callback endpoint
  throttle("oauth/callback", limit: 10, period: 10.minutes) do |req|
    req.ip if req.path.include?("/zerodha/oauth/callback")
  end

  # Throttle API configuration endpoints
  throttle("api_configurations/create", limit: 10, period: 1.hour) do |req|
    if req.path == "/api_configurations" && req.post?
      req.cookies["session_id"] || req.ip
    end
  end

  # Throttle instrument listing (potentially expensive)
  throttle("instruments/index", limit: 60, period: 1.minute) do |req|
    req.ip if req.path == "/instruments" && req.get?
  end

  # Block requests that fail login too many times
  blocklist("block-failed-logins") do |req|
    # Count failed login attempts
    Rack::Attack::Allow2Ban.filter(req.ip, maxretry: 5, findtime: 10.minutes, bantime: 1.hour) do
      # Return true to increment counter if this is a failed login
      req.path == "/session" && req.post? && req.env["rack.attack.matched"] == "login/ip"
    end
  end

  # Exponential backoff for failed login attempts
  throttle("login/ip", limit: 5, period: 20.seconds) do |req|
    req.ip if req.path == "/session" && req.post?
  end

  # More strict throttling after first throttle
  throttle("login/ip/strict", limit: 10, period: 5.minutes) do |req|
    req.ip if req.path == "/session" && req.post?
  end

  # Custom response for throttled requests
  self.throttled_responder = lambda do |request|
    match_data = request.env["rack.attack.match_data"]
    now = match_data[:epoch_time]

    headers = {
      "RateLimit-Limit" => match_data[:limit].to_s,
      "RateLimit-Remaining" => "0",
      "RateLimit-Reset" => (now + (match_data[:period] - (now % match_data[:period]))).to_s
    }

    [ 429, headers, [ "Too many requests. Please try again later.\n" ] ]
  end

  # Custom response for blocked requests
  self.blocklisted_responder = lambda do |request|
    [ 403, {}, [ "Your IP has been blocked due to suspicious activity.\n" ] ]
  end

  # Log blocked and throttled requests
  ActiveSupport::Notifications.subscribe("rack.attack") do |name, start, finish, request_id, payload|
    req = payload[:request]

    if [ :throttle, :blocklist ].include?(req.env["rack.attack.match_type"])
      logger.error "[Rack::Attack] #{req.env['rack.attack.match_type']} - IP: #{req.ip} - Path: #{req.path}"

      # Report to Sentry in production
      # if Rails.env.production?
      #   Sentry.capture_message(
      #     "Rate limit exceeded",
      #     level: :warning,
      #     extra: {
      #       ip: req.ip,
      #       path: req.path,
      #       match_type: req.env["rack.attack.match_type"],
      #       match_discriminator: req.env["rack.attack.match_discriminator"]
      #     }
      #   )
      # end
    end
  end

  def self.logger
    @job_logger ||= begin
      log_file_path = Rails.root.join("log", "rack_attack.log").to_s
      FileUtils.mkdir_p(File.dirname(log_file_path))

      logger = Logger.new(log_file_path)
      logger
    end
  end
end
