require "sentry-ruby"
Sentry.init do |config|
  config.dsn = Rails.application.credentials.sentry_dns
  config.max_breadcrumbs = 30
  # get breadcrumbs from logs
  config.breadcrumbs_logger = [ :sentry_logger, :http_logger ]
  config.debug = true
  # Add data like request headers and IP for users, if applicable;
  # see https://docs.sentry.io/platforms/ruby/data-management/data-collected/ for more info
  config.send_default_pii = true
end
