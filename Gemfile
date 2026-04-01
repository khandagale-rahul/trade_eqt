source "https://rubygems.org"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.2"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"
# Use postgresql as the database for Active Record
gem "pg", "~> 1.1"
gem "sqlite3", "~> 2.9.0"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"
# Build JSON APIs with ease [https://github.com/rails/jbuilder]
gem "jbuilder"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Use the database-backed adapters for Rails.cache, Active Job, and Action Cable
gem "solid_cache"
gem "solid_cable"

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Deploy this application anywhere as a Docker container [https://kamal-deploy.org]
gem "kamal", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
gem "image_processing", "~> 1.2"

# gems added after initial project setup
gem "haml-rails", "~> 3.0.0"
gem "rest-client", "~> 2.1.0"
gem "csv", "~> 3.3.5"
gem "sidekiq", "~> 8.1.0"
gem "sidekiq-cron", "~> 2.3.1"
gem "sidekiq-unique-jobs", "~> 8.0.13"
gem "aasm", "~> 5.5.2"
gem "redis", "~> 5.4.1"
gem "connection_pool", "~> 3.0.2"
gem "websocket-client-simple"
gem "sentry-rails", "~> 6.3.0"
gem "sentry-sidekiq", "~> 6.3.0"
gem "rack-attack", "~> 6.8.0"
gem "pagy", "~> 43.4"
gem "ransack", "~> 4.2"
gem "mongoid", "~> 9.0"
gem "paper_trail"
gem "omniauth-google-oauth2", "~> 1.2"
gem "awesome_print", "~> 1.9.2"

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"
  gem "bullet", "~> 8.1.0"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", "~> 8.0.2", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false

  # Use RSpec for testing [https://rspec.info/]
  gem "rspec-rails"
  gem "factory_bot_rails"
  gem "faker"
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"
  gem "rack-mini-profiler", "~> 4.0.1"
  # Diagramming tool for Rails applications [https://github.com/voormedia/rails-erd]
  gem "rails-erd", "1.7.2", require: false
  gem "letter_opener"

  # Capistrano deployment
  gem "capistrano", "~> 3.20.0", require: false
  gem "capistrano-rails", "~> 1.6", require: false
  gem "capistrano-bundler", "~> 2.1", require: false
  gem "capistrano-rvm", require: false
end

group :development, :production do
  gem "rails_performance", "1.6.0"
end

group :test do
  # Use system testing [https://guides.rubyonrails.org/testing.html#system-testing]
  gem "capybara"
  gem "selenium-webdriver"
  gem "shoulda-matchers", "~> 7.0"
  gem "webmock"
  gem "rspec-sidekiq"
end
