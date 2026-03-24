# config valid for current version and patch releases of Capistrano
Rake::Task["deploy:migrate"].clear_actions

lock "~> 3.20.0"

set :application, "trade_eqt"
set :repo_url, "git@github.com:khandagale-rahul/trade_eqt.git"

# Default branch is :main
set :branch, "main"

# Default deploy_to directory is /var/www/my_app_name
set :deploy_to, "/var/www/trade_eqt"

# Default value for :format is :airbrussh.
set :format, :airbrussh

# You can configure the Airbrussh format using :format_options.
set :format_options, command_output: true, log_file: "log/capistrano.log", color: :auto, truncate: :auto

# Default value for :pty is false
set :pty, true

set :default_shell, "/bin/bash -l"

# Default value for :linked_files is []
append :linked_files, "config/credentials/production.key", "config/credentials/production.yml.enc", "config/database.yml"

# Default value for linked_dirs is []
append :linked_dirs, "log", "tmp/pids", "tmp/cache", "tmp/sockets", "public/system", "public/uploads", "storage"

# Default value for default_env is {}
set :default_env, {
  path: "/usr/share/rvm/gems/ruby-4.0.1/bin:/usr/share/rvm/gems/ruby-4.0.1@global/bin:/usr/share/rvm/rubies/ruby-4.0.1/bin:$PATH",
  gem_home: "/usr/share/rvm/gems/ruby-4.0.1",
  gem_path: "/usr/share/rvm/gems/ruby-4.0.1:/usr/share/rvm/gems/ruby-4.0.1@global"
}

# Default value for local_user is ENV['USER']
# set :local_user, -> { `git config user.name`.chomp }

# Default value for keep_releases is 5
set :keep_releases, 10

# Uncomment the following to require manually verifying the host key before first deploy.
# set :ssh_options, verify_host_key: :secure

# RVM settings
set :rvm_type, :system
set :rvm_custom_path, "/usr/share/rvm"  # Custom RVM installation path
set :rvm_ruby_version, "ruby-4.0.1"

# =============================================================================
# Service definitions per role
# =============================================================================

# Instance A (Trading Engine) services
set :trading_services, %w[
  sidekiq-default
  sidekiq-order-processing
  sidekiq-strategy-execution
]

# Instance B (Market Data Engine) services
set :market_data_services, %w[
  sidekiq-market-data
  sidekiq-candle-sync
  zerodha-ws-1
  zerodha-ws-2
  tick-stream-consumer
]

# All services (for reference / manual operations)
set :custom_services, -> { fetch(:trading_services) + fetch(:market_data_services) }

# =============================================================================
# Deploy tasks
# =============================================================================

namespace :deploy do
  # ---------------------------------------------------------------------------
  # Instance A — Trading Engine
  # ---------------------------------------------------------------------------
  desc "Restart all Instance A (Trading Engine) services"
  task :restart_trading_services do
    on roles(:app) do
      fetch(:trading_services).each do |service|
        execute :sudo, :systemctl, :restart, service
      end
    end
  end

  task :restart_puma do
    on roles(:app) do
      execute :sudo, :systemctl, :restart, :puma
    end
  end

  task :restart_sidekiq_default do
    on roles(:app) do
      execute :sudo, :systemctl, :restart, "sidekiq-default"
    end
  end

  task :restart_sidekiq_order_processing do
    on roles(:app) do
      execute :sudo, :systemctl, :restart, "sidekiq-order-processing"
    end
  end

  task :restart_sidekiq_strategy_execution do
    on roles(:app) do
      execute :sudo, :systemctl, :restart, "sidekiq-strategy-execution"
    end
  end

  # ---------------------------------------------------------------------------
  # Instance B — Market Data Engine
  # ---------------------------------------------------------------------------
  desc "Restart all Instance B (Market Data Engine) services"
  task :restart_market_data_services do
    on roles(:market_data) do
      fetch(:market_data_services).each do |service|
        execute :sudo, :systemctl, :restart, service
      end
    end
  end

  task :restart_sidekiq_market_data do
    on roles(:market_data) do
      execute :sudo, :systemctl, :restart, "sidekiq-market-data"
    end
  end

  task :restart_sidekiq_candle_sync do
    on roles(:market_data) do
      execute :sudo, :systemctl, :restart, "sidekiq-candle-sync"
    end
  end

  task :restart_zerodha_ws do
    on roles(:market_data) do
      execute :sudo, :systemctl, :restart, "zerodha-ws-1"
      execute :sudo, :systemctl, :restart, "zerodha-ws-2"
    end
  end

  task :restart_tick_stream_consumer do
    on roles(:market_data) do
      execute :sudo, :systemctl, :restart, "tick-stream-consumer"
    end
  end

  # ---------------------------------------------------------------------------
  # Cross-instance
  # ---------------------------------------------------------------------------
  desc "Restart all services on all instances"
  task :restart_all_services do
    invoke "deploy:restart_trading_services"
    invoke "deploy:restart_market_data_services"
  end

  desc "Migrate database (runs from Instance A, targets Instance C PostgreSQL)"
  task :migrate_all do
    on roles(:app), in: :sequence, wait: 1 do
      within release_path do
        with rails_env: fetch(:rails_env) do
          execute :bundle, :exec, :rails, "db:migrate"
        end
      end
    end
  end

  desc "Create MongoDB indexes via Mongoid"
  task :mongoid_create_indexes do
    on roles(:app), in: :sequence, wait: 1 do
      within release_path do
        with rails_env: fetch(:rails_env) do
          execute :bundle, :exec, :rails, "db:mongoid:create_indexes"
        end
      end
    end
  end
end

# =============================================================================
# Post-deploy hooks
# =============================================================================
after "deploy:publishing", "deploy:migrate_all"
after "deploy:migrate_all", "deploy:mongoid_create_indexes"
after "deploy:publishing", "deploy:restart_puma"

after "deploy:publishing", "deploy:restart_trading_services"
after "deploy:publishing", "deploy:restart_market_data_services"
