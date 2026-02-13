# Instance A — Trading Engine
# Runs: Puma, Sidekiq (default queue), Nginx, Redis
server "3.6.78.133", user: "ubuntu", roles: %w[app db web]

# Instance C — Market Data Engine
# Runs: zerodha_ws, tick_stream_consumer, Sidekiq (market_data + candle_sync queues), Redis (local streams)
# Replace INSTANCE_C_IP with actual IP before first multi-instance deploy
# server "INSTANCE_C_IP", user: "ubuntu", roles: %w[market_data]

# Custom SSH Options
set :ssh_options, {
  keys: %w[~/.ssh/id_rsa],
  forward_agent: true,
  auth_methods: %w[publickey]
}

# Rails environment
set :rails_env, "production"
set :rack_env, "production"
