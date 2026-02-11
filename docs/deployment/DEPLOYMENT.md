# Capistrano Deployment Guide for TradeEqt

This guide covers deploying TradeEqt using Capistrano with Nginx, Puma, RVM, and systemd services.

## Architecture

- **Nginx**: SSL termination with Let's Encrypt
- **Puma**: Application server (Unix socket, no SSL)
- **RVM**: System-wide Ruby version manager
- **Redis**: Running on localhost
- **PostgreSQL**: Separate dedicated server
- **Domain**: rails-zero.in
- **Deploy user**: ubuntu
- **Deploy path**: /var/www/trade_eqt
- **Ruby version**: 3.4.5

## Required Services

The application requires 6 systemd services:

1. **puma** - Web server
2. **sidekiq-candle-sync** - Sidekiq queue for candle sync (1 worker, rate-limited)
3. **sidekiq-default** - Sidekiq queue for all other jobs (10 workers)
4. **zerodha-ws-1** - WebSocket connection manager batch 1
5. **zerodha-ws-2** - WebSocket connection manager batch 2
6. **tick-stream-consumer** - Redis stream consumer for tick aggregation

## Server Prerequisites

### 1. Install Ruby 3.4.5 via RVM (system-wide)

```bash
# Install RVM (system-wide)
curl -sSL https://get.rvm.io | sudo bash -s stable
sudo usermod -aG rvm ubuntu

# Reload shell or login again, then:
rvm install 3.4.5
rvm use 3.4.5 --default
gem install bundler
```

### 2. Install PostgreSQL Client

```bash
sudo apt-get update
sudo apt-get install -y postgresql-client libpq-dev
```

### 3. Install Redis

```bash
sudo apt-get install -y redis-server
sudo systemctl enable redis-server
sudo systemctl start redis-server
```

### 4. Install Nginx

```bash
sudo apt-get install -y nginx
sudo systemctl enable nginx
sudo systemctl start nginx
```

### 5. Install Certbot for Let's Encrypt

```bash
sudo apt-get install -y certbot python3-certbot-nginx
```

### 6. Setup SSH Key for Ubuntu User

Note: The `ubuntu` user already exists by default on Ubuntu systems. Ensure it has sudo privileges:

```bash
# Verify ubuntu user has sudo access (should already be configured)
sudo -l

# If needed, add to sudo group:
sudo usermod -aG sudo ubuntu

# Switch to ubuntu user
sudo su - ubuntu
mkdir -p ~/.ssh
chmod 700 ~/.ssh
# Add your public key to ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys
```

### 7. Create Deployment Directory

```bash
sudo mkdir -p /var/www/trade_eqt
sudo chown ubuntu:ubuntu /var/www/trade_eqt
```

### 8. Setup SSH Key for GitHub (Ubuntu User)

```bash
sudo su - ubuntu
ssh-keygen -t ed25519 -C "ubuntu@rails-zero.in"
# Add ~/.ssh/id_ed25519.pub to GitHub as a deploy key
# Test connection: ssh -T git@github.com
```

## Systemd Service Files

Create the following service files in `/etc/systemd/system/` on your production server.

### 1. /etc/systemd/system/puma.service

```ini
[Unit]
Description=Puma HTTP Server for TradeEqt
After=network.target

[Service]
Type=notify

# User and group under which the service will run
User=ubuntu
Group=ubuntu

# The environment file with variables
Environment=RAILS_ENV=production
Environment=RACK_ENV=production

# Working directory
WorkingDirectory=/var/www/trade_eqt/current

# Load RVM environment
ExecStart=/bin/bash -lc 'source /etc/profile.d/rvm.sh && bundle exec puma -C /var/www/trade_eqt/current/config/puma.rb'

# Restart policy
Restart=always
RestartSec=10

# Output to syslog
StandardOutput=journal
StandardError=journal
SyslogIdentifier=puma

[Install]
WantedBy=multi-user.target
```

### 2. /etc/systemd/system/sidekiq-candle-sync.service

```ini
[Unit]
Description=Sidekiq Candle Sync Worker for TradeEqt
After=network.target redis.service

[Service]
Type=simple

# User and group
User=ubuntu
Group=ubuntu

# The environment
Environment=RAILS_ENV=production
Environment=RACK_ENV=production

# Working directory
WorkingDirectory=/var/www/trade_eqt/current

# Load RVM and start Sidekiq
ExecStart=/bin/bash -lc 'source /etc/profile.d/rvm.sh && bundle exec sidekiq -q candle_sync -c 1'

# Restart policy
Restart=always
RestartSec=10

# Output to syslog
StandardOutput=journal
StandardError=journal
SyslogIdentifier=sidekiq-candle-sync

# Graceful shutdown
TimeoutStopSec=30
KillMode=process

[Install]
WantedBy=multi-user.target
```

### 3. /etc/systemd/system/sidekiq-default.service

```ini
[Unit]
Description=Sidekiq Default Worker for TradeEqt
After=network.target redis.service

[Service]
Type=simple

# User and group
User=ubuntu
Group=ubuntu

# The environment
Environment=RAILS_ENV=production
Environment=RACK_ENV=production

# Working directory
WorkingDirectory=/var/www/trade_eqt/current

# Load RVM and start Sidekiq
ExecStart=/bin/bash -lc 'source /etc/profile.d/rvm.sh && bundle exec sidekiq -q default -c 10'

# Restart policy
Restart=always
RestartSec=10

# Output to syslog
StandardOutput=journal
StandardError=journal
SyslogIdentifier=sidekiq-default

# Graceful shutdown
TimeoutStopSec=30
KillMode=process

[Install]
WantedBy=multi-user.target
```

### 4. /etc/systemd/system/zerodha-ws-1.service

```ini
[Unit]
Description=Zerodha WebSocket Connection Manager Batch 1 for TradeEqt
After=network.target redis.service

[Service]
Type=simple

# User and group
User=ubuntu
Group=ubuntu

# The environment
Environment=RAILS_ENV=production
Environment=RACK_ENV=production

# Working directory
WorkingDirectory=/var/www/trade_eqt/current

# Load RVM and start WebSocket supervisor
ExecStart=/bin/bash -lc 'source /etc/profile.d/rvm.sh && bundle exec ruby bin/zerodha_ws --batch=1'

# Restart policy
Restart=always
RestartSec=10

# Output to syslog
StandardOutput=journal
StandardError=journal
SyslogIdentifier=zerodha-ws-1

[Install]
WantedBy=multi-user.target
```

### 5. /etc/systemd/system/zerodha-ws-2.service

```ini
[Unit]
Description=Zerodha WebSocket Connection Manager Batch 2 for TradeEqt
After=network.target redis.service

[Service]
Type=simple

# User and group
User=ubuntu
Group=ubuntu

# The environment
Environment=RAILS_ENV=production
Environment=RACK_ENV=production

# Working directory
WorkingDirectory=/var/www/trade_eqt/current

# Load RVM and start WebSocket supervisor
ExecStart=/bin/bash -lc 'source /etc/profile.d/rvm.sh && bundle exec ruby bin/zerodha_ws --batch=2'

# Restart policy
Restart=always
RestartSec=10

# Output to syslog
StandardOutput=journal
StandardError=journal
SyslogIdentifier=zerodha-ws-2

[Install]
WantedBy=multi-user.target
```

### 6. /etc/systemd/system/tick-stream-consumer.service

```ini
[Unit]
Description=Tick Stream Consumer for TradeEqt
After=network.target redis.service

[Service]
Type=simple

# User and group
User=ubuntu
Group=ubuntu

# The environment
Environment=RAILS_ENV=production
Environment=RACK_ENV=production

# Working directory
WorkingDirectory=/var/www/trade_eqt/current

# Load RVM and start consumer
ExecStart=/bin/bash -lc 'source /etc/profile.d/rvm.sh && bundle exec ruby bin/tick_stream_consumer'

# Restart policy
Restart=always
RestartSec=10

# Output to syslog
StandardOutput=journal
StandardError=journal
SyslogIdentifier=tick-stream-consumer

[Install]
WantedBy=multi-user.target
```

### Enable All Services

After creating all service files:

```bash
sudo systemctl daemon-reload
sudo systemctl enable puma sidekiq-candle-sync sidekiq-default zerodha-ws-1 zerodha-ws-2 tick-stream-consumer
```

## Nginx Configuration

### /etc/nginx/sites-available/trade_eqt

```nginx
upstream puma_trade_eqt {
  server unix:///var/www/trade_eqt/shared/tmp/sockets/puma.sock fail_timeout=0;
}

# Redirect HTTP to HTTPS
server {
  listen 80;
  listen [::]:80;
  server_name rails-zero.in www.rails-zero.in;

  # ACME challenge for Let's Encrypt
  location /.well-known/acme-challenge/ {
    root /var/www/certbot;
  }

  location / {
    return 301 https://$server_name$request_uri;
  }
}

# HTTPS server
server {
  listen 443 ssl http2;
  listen [::]:443 ssl http2;
  server_name rails-zero.in www.rails-zero.in;

  # Document root
  root /var/www/trade_eqt/current/public;

  # SSL certificates (Let's Encrypt)
  ssl_certificate /etc/letsencrypt/live/rails-zero.in/fullchain.pem;
  ssl_certificate_key /etc/letsencrypt/live/rails-zero.in/privkey.pem;

  # SSL configuration
  ssl_protocols TLSv1.2 TLSv1.3;
  ssl_prefer_server_ciphers on;
  ssl_ciphers 'ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:DHE-RSA-AES128-GCM-SHA256:DHE-RSA-AES256-GCM-SHA384';
  ssl_session_cache shared:SSL:10m;
  ssl_session_timeout 10m;
  ssl_session_tickets off;

  # HSTS (uncomment after testing)
  # add_header Strict-Transport-Security "max-age=31536000; includeSubDomains; preload" always;

  # Security headers
  add_header X-Frame-Options "SAMEORIGIN" always;
  add_header X-Content-Type-Options "nosniff" always;
  add_header X-XSS-Protection "1; mode=block" always;

  # Client body size (adjust as needed for file uploads)
  client_max_body_size 100M;

  # Try to serve static files directly, otherwise pass to Puma
  try_files $uri/index.html $uri @puma;

  # Health check endpoint (bypass Puma for /up)
  location = /up {
    access_log off;
    return 200 "OK\n";
    add_header Content-Type text/plain;
  }

  # Puma upstream
  location @puma {
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header X-Forwarded-Ssl on;
    proxy_set_header X-Forwarded-Port $server_port;
    proxy_set_header X-Forwarded-Host $host;
    proxy_set_header Host $http_host;
    proxy_redirect off;
    proxy_pass http://puma_trade_eqt;

    # WebSocket support (if needed)
    proxy_http_version 1.1;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection "upgrade";
  }

  # Rails assets (caching)
  location ~* ^/assets/ {
    gzip_static on;
    expires max;
    add_header Cache-Control public;
  }

  # Rails packs (caching)
  location ~* ^/packs/ {
    gzip_static on;
    expires max;
    add_header Cache-Control public;
  }

  # Error pages
  error_page 500 502 503 504 /500.html;
  location = /500.html {
    root /var/www/trade_eqt/current/public;
  }
}
```

### Enable Nginx Site

```bash
sudo ln -s /etc/nginx/sites-available/trade_eqt /etc/nginx/sites-enabled/
sudo nginx -t
sudo systemctl reload nginx
```

## Environment Configuration

### Create Shared Environment Files

On the server, create `/var/www/trade_eqt/shared/.env`:

```bash
RAILS_ENV=production
RACK_ENV=production
DATABASE_HOST=<PostgreSQL server IP>
DATABASE_PORT=5432
DATABASE_USERNAME=<db_user>
DATABASE_PASSWORD=<db_password>
REDIS_URL=redis://localhost:6379/0
REDIS_WS_URL=redis://localhost:6379/1
SECRET_KEY_BASE=<generate with: rails secret>
```

### Upload Credentials

Upload your Rails credentials to the server:

```bash
# On server as ubuntu user
mkdir -p /var/www/trade_eqt/shared/config
# Then upload from local:
scp config/master.key ubuntu@SERVER_IP:/var/www/trade_eqt/shared/config/
scp config/credentials/production.key ubuntu@SERVER_IP:/var/www/trade_eqt/shared/config/
```

## SSL Certificate Setup

After first deployment, obtain SSL certificate:

```bash
sudo certbot --nginx -d rails-zero.in -d www.rails-zero.in
```

Certbot will automatically configure Nginx. You can then update the Nginx config with the template provided above.

## Local Deployment Setup

### 1. Install Capistrano Gems

```bash
bundle install
```

### 2. Update Production Server IP

Edit `config/deploy/production.rb` and replace `SERVER_IP` with your actual server IP or hostname:

```ruby
server "YOUR_SERVER_IP", user: "ubuntu", roles: %w{app db web}
```

### 3. Test SSH Connection

```bash
ssh ubuntu@YOUR_SERVER_IP
```

## First Deployment

### 1. Deploy Application

```bash
bundle exec cap production deploy
```

### 2. Setup Database (First Time Only)

SSH into the server and run:

```bash
cd /var/www/trade_eqt/current
RAILS_ENV=production bundle exec rails db:create db:migrate db:seed
```

### 3. Start All Services

```bash
sudo systemctl start puma sidekiq-candle-sync sidekiq-default zerodha-ws-1 zerodha-ws-2 tick-stream-consumer
```

### 4. Verify Service Status

```bash
sudo systemctl status puma
sudo systemctl status sidekiq-candle-sync
sudo systemctl status sidekiq-default
sudo systemctl status zerodha-ws-1
sudo systemctl status zerodha-ws-2
sudo systemctl status tick-stream-consumer
```

## Subsequent Deployments

For subsequent deployments, simply run:

```bash
bundle exec cap production deploy
```

Capistrano will automatically:
- Pull latest code from GitHub
- Install dependencies
- Run migrations
- Compile assets
- Restart all services

## Troubleshooting

### View Service Logs

```bash
sudo journalctl -u puma -f
sudo journalctl -u sidekiq-default -f
sudo journalctl -u sidekiq-candle-sync -f
sudo journalctl -u zerodha-ws-1 -f
sudo journalctl -u zerodha-ws-2 -f
sudo journalctl -u tick-stream-consumer -f
```

### Restart Individual Service

```bash
sudo systemctl restart puma
sudo systemctl restart sidekiq-default
# etc.
```

### Check Nginx Errors

```bash
sudo tail -f /var/log/nginx/error.log
```

### Rails Logs

```bash
tail -f /var/www/trade_eqt/current/log/production.log
```

### Common Issues

**Issue: Services fail to start after deployment**

Check if the RVM path is correct in service files:

```bash
which ruby
# Should show: /usr/local/rvm/rubies/ruby-3.4.5/bin/ruby
```

**Issue: Puma socket not found**

Ensure the socket directory exists:

```bash
ls -la /var/www/trade_eqt/shared/tmp/sockets/
```

**Issue: Permission denied errors**

Ensure ubuntu user owns the deployment directory:

```bash
sudo chown -R deploy:deploy /var/www/trade_eqt
```

## Verification Checklist

After deployment, verify:

1. ✅ Visit https://rails-zero.in - should show the application
2. ✅ All 6 services running: `sudo systemctl status puma sidekiq-candle-sync sidekiq-default zerodha-ws-1 zerodha-ws-2 tick-stream-consumer`
3. ✅ Nginx serving static assets: view page source and check CSS/JS loads
4. ✅ SSL certificate valid: https://www.ssllabs.com/ssltest/
5. ✅ Redis connection: `redis-cli ping`
6. ✅ Database connection: SSH to server, run `RAILS_ENV=production bundle exec rails console`, then `ActiveRecord::Base.connection.active?`
7. ✅ WebSocket subscriptions working: monitor service logs
8. ✅ Sidekiq processing jobs: visit `/sidekiq` (if enabled in routes)

## Production Maintenance

### Restarting Services

```bash
# Restart all services
sudo systemctl restart puma sidekiq-candle-sync sidekiq-default zerodha-ws-1 zerodha-ws-2 tick-stream-consumer

# Or use Capistrano
bundle exec cap production deploy:restart
```

### Database Backups

Setup automated PostgreSQL backups on the database server.

### Log Rotation

Rails logs are automatically rotated via the `Logs::RotateJob` that runs daily at 08:00.

### Monitoring

- Service health: `sudo systemctl status <service-name>`
- Rails logs: `/var/www/trade_eqt/current/log/production.log`
- Job logs: `/var/www/trade_eqt/current/log/sidekiq/`
- Service logs: `/var/www/trade_eqt/current/log/services/`
- Nginx logs: `/var/log/nginx/access.log` and `/var/log/nginx/error.log`
- Systemd journals: `sudo journalctl -u <service-name>`

## Rollback

If a deployment causes issues, rollback to the previous release:

```bash
bundle exec cap production deploy:rollback
```

## Additional Notes

- The deployment uses Git deploy strategy (not archive)
- 5 releases are kept by default (configurable via `keep_releases` in deploy.rb)
- Capistrano creates releases directory structure: `/var/www/trade_eqt/{releases, current, shared}`
- The `current` symlink always points to the latest deployed release
- Shared files and directories persist across deployments
