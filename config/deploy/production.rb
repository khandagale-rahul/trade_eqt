# Single Instance Deployment — All roles on one server (4GB RAM, 2 core minimum)
# Runs: Puma, all Sidekiq queues, zerodha_ws, tick_stream_consumer, PostgreSQL, Redis, Nginx
server "3.6.78.133", user: "ubuntu", roles: %w[app web market_data db]

# Custom SSH Options
set :ssh_options, {
  keys: %w[~/.ssh/id_rsa],
  forward_agent: true,
  auth_methods: %w[publickey]
}

# Rails environment
set :rails_env, "production"
set :rack_env, "production"
