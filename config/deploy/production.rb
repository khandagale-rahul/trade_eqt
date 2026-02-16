# Instance A — Trading Engine (2GB RAM, 2 core)
# Runs: Puma, Sidekiq (default, order_processing, strategy_execution queues), Nginx, Redis
server "3.6.78.133", user: "ubuntu", roles: %w[app web]

# Instance B — Market Data Engine (2GB RAM, 2 core)
# Runs: zerodha_ws, tick_stream_consumer, Sidekiq (market_data + candle_sync queues), Redis (local streams)
# Replace INSTANCE_B_IP with actual IP before first multi-instance deploy
# server "INSTANCE_B_IP", user: "ubuntu", roles: %w[market_data]

# Instance C — PostgreSQL Database
# Managed separately; no Capistrano deployment. Both Instance A and B connect via private IP.
# Replace INSTANCE_C_IP with actual IP
# server "INSTANCE_C_IP", user: "ubuntu", roles: %w[db]

# Custom SSH Options
set :ssh_options, {
  keys: %w[~/.ssh/id_rsa],
  forward_agent: true,
  auth_methods: %w[publickey]
}

# Rails environment
set :rails_env, "production"
set :rack_env, "production"
