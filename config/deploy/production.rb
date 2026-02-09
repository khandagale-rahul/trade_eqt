# server-based syntax
# ======================
# Defines a single server with a list of roles and multiple properties.
# Replace SERVER_IP with your actual server IP or hostname
server "3.6.78.133", user: "ubuntu", roles: %w[app db web]

# role-based syntax
# ==================
# Defines a role with one or multiple servers. The primary server in each
# group is considered to be the first unless any hosts have the primary
# property set.
# role :app, %w{deploy@SERVER_IP}
# role :web, %w{deploy@SERVER_IP}
# role :db,  %w{deploy@SERVER_IP}

# Custom SSH Options
# ==================
# You may pass any option but keep in mind that net/ssh understands a
# limited set of options, consult the Net::SSH documentation.
set :ssh_options, {
  keys: %w[~/.ssh/id_rsa],
  forward_agent: true,
  auth_methods: %w[publickey]
}

# Rails environment
set :rails_env, "production"
set :rack_env, "production"
