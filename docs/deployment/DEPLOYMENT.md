# Capistrano Deployment Guide for TradeEqt

This guide covers deploying TradeEqt using Capistrano with Nginx, Puma, RVM, and systemd services.

## Architecture

Three-instance deployment with separated concerns:

```
Instance A (Trading Engine)          Instance B (PostgreSQL)       Instance C (Market Data Engine)
├── Nginx + Puma                     └── PostgreSQL                ├── zerodha-ws-1, zerodha-ws-2
├── Redis (app cache, LTP,                                        ├── tick-stream-consumer
│   Sidekiq jobs, WS coordination)                                ├── Redis (local: tick streams,
├── Sidekiq-default (-c 5)                                        │   in-flight candle aggregation)
│   ├── Strategy execution                                        ├── Sidekiq-market-data (-c 3)
│   ├── Order placement                                           │   ├── MarketData::Timeframe::Flush5mJob
│   ├── Notifications                                             │   ├── WS HealthCheck/Start/Stop
│   └── Instrument import                                         │   └── MarketData::Maintenance::TrimTickStreamJob
└── Domain: rails-zero.in                                         └── Sidekiq-candle-sync (-c 1)
```

**Shared infrastructure:**
- **RVM**: System-wide Ruby version manager (all instances)
- **Deploy user**: ubuntu
- **Deploy path**: /var/www/trade_eqt
- **Ruby version**: 3.4.5

**Redis topology:**
- Instance A Redis: app cache, LTP (`ltp:{id}`), Sidekiq jobs (db-1), WS coordination (db-2)
- Instance C Redis: tick streams (`stream:ticks`), in-flight candle hashes (`candle:5m:*`)
- Instance C connects to Instance A Redis for Sidekiq, LTP writes, and WS coordination

**Key env variable:** `REDIS_STREAM_URL` — on Instance C points to local Redis; on Instance A defaults to `REDIS_URL`.

## Required Services

### Instance A (Trading Engine) — 2 services

1. **puma** - Web server
2. **sidekiq-default** - Sidekiq for strategy/order/notification jobs (5 workers)

### Instance C (Market Data Engine) — 5 services

1. **sidekiq-market-data** - Sidekiq for candle flush, WS control, stream trim (3 workers)
2. **sidekiq-candle-sync** - Sidekiq for historical candle sync (1 worker, rate-limited)
3. **zerodha-ws-1** - WebSocket connection manager batch 1
4. **zerodha-ws-2** - WebSocket connection manager batch 2
5. **tick-stream-consumer** - Redis stream consumer for tick aggregation

## Server Prerequisites

### Common (Instance A and Instance C)

#### 1. Install Ruby 3.4.5 via RVM (system-wide)

```bash
curl -sSL https://get.rvm.io | sudo bash -s stable
sudo usermod -aG rvm ubuntu
# Reload shell or login again, then:
rvm install 3.4.5
rvm use 3.4.5 --default
gem install bundler
```

#### 2. Install PostgreSQL Client

```bash
sudo apt-get update
sudo apt-get install -y postgresql-client libpq-dev
```

#### 3. Install Redis

```bash
sudo apt-get install -y redis-server
sudo systemctl enable redis-server
sudo systemctl start redis-server
```

#### 4. Setup SSH Key for Ubuntu User

```bash
sudo -l
sudo usermod -aG sudo ubuntu
sudo su - ubuntu
mkdir -p ~/.ssh
chmod 700 ~/.ssh
# Add your public key to ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys
```

#### 5. Create Deployment Directory

```bash
sudo mkdir -p /var/www/trade_eqt
sudo chown ubuntu:ubuntu /var/www/trade_eqt
```

#### 6. Setup SSH Key for GitHub (Ubuntu User)

```bash
sudo su - ubuntu
ssh-keygen -t ed25519 -C "ubuntu@rails-zero.in"
# Add ~/.ssh/id_ed25519.pub to GitHub as a deploy key
# Test connection: ssh -T git@github.com
```

### Instance A Only

#### Install Nginx + Certbot

```bash
sudo apt-get install -y nginx certbot python3-certbot-nginx
sudo systemctl enable nginx
sudo systemctl start nginx
```

#### Configure Redis for remote access (Instance C)

Edit `/etc/redis/redis.conf`:
```
bind 127.0.0.1 <INSTANCE_A_PRIVATE_IP>
requirepass <strong-redis-password>
```

```bash
sudo systemctl restart redis-server
```

**Security Group**: Allow inbound TCP 6379 from Instance C private IP only.

### Instance C Only

No Nginx needed. Redis is local-only (default `bind 127.0.0.1` is fine).

## Systemd Service Files

### Instance A (Trading Engine)

Create in `/etc/systemd/system/` on Instance A.

#### /etc/systemd/system/puma.service

```ini
[Unit]
Description=Puma HTTP Server for TradeEqt
After=network.target

[Service]
Type=notify
User=ubuntu
Group=ubuntu
Environment=RAILS_ENV=production
Environment=RACK_ENV=production
WorkingDirectory=/var/www/trade_eqt/current
ExecStart=/bin/bash -lc 'source /etc/profile.d/rvm.sh && bundle exec puma -C /var/www/trade_eqt/current/config/puma.rb'
Restart=always
RestartSec=10
StandardOutput=journal
StandardError=journal
SyslogIdentifier=puma

[Install]
WantedBy=multi-user.target
```

#### /etc/systemd/system/sidekiq-default.service

```ini
[Unit]
Description=Sidekiq Default Worker for TradeEqt
After=network.target redis.service

[Service]
Type=simple
User=ubuntu
Group=ubuntu
Environment=RAILS_ENV=production
Environment=RACK_ENV=production
WorkingDirectory=/var/www/trade_eqt/current
ExecStart=/bin/bash -lc 'source /etc/profile.d/rvm.sh && bundle exec sidekiq -q default -c 5'
Restart=always
RestartSec=10
StandardOutput=journal
StandardError=journal
SyslogIdentifier=sidekiq-default
TimeoutStopSec=30
KillMode=process

[Install]
WantedBy=multi-user.target
```

#### Enable Instance A Services

```bash
sudo systemctl daemon-reload
sudo systemctl enable puma sidekiq-default
```

### Instance C (Market Data Engine)

Create in `/etc/systemd/system/` on Instance C.

#### /etc/systemd/system/sidekiq-market-data.service

```ini
[Unit]
Description=Sidekiq Market Data Worker for TradeEqt
After=network.target redis.service

[Service]
Type=simple
User=ubuntu
Group=ubuntu
Environment=RAILS_ENV=production
Environment=RACK_ENV=production
WorkingDirectory=/var/www/trade_eqt/current
ExecStart=/bin/bash -lc 'source /etc/profile.d/rvm.sh && bundle exec sidekiq -q market_data -c 3'
Restart=always
RestartSec=10
StandardOutput=journal
StandardError=journal
SyslogIdentifier=sidekiq-market-data
TimeoutStopSec=30
KillMode=process

[Install]
WantedBy=multi-user.target
```

#### /etc/systemd/system/sidekiq-candle-sync.service

```ini
[Unit]
Description=Sidekiq Candle Sync Worker for TradeEqt
After=network.target redis.service

[Service]
Type=simple
User=ubuntu
Group=ubuntu
Environment=RAILS_ENV=production
Environment=RACK_ENV=production
WorkingDirectory=/var/www/trade_eqt/current
ExecStart=/bin/bash -lc 'source /etc/profile.d/rvm.sh && bundle exec sidekiq -q candle_sync -c 1'
Restart=always
RestartSec=10
StandardOutput=journal
StandardError=journal
SyslogIdentifier=sidekiq-candle-sync
TimeoutStopSec=30
KillMode=process

[Install]
WantedBy=multi-user.target
```

#### /etc/systemd/system/zerodha-ws-1.service

```ini
[Unit]
Description=Zerodha WebSocket Connection Manager Batch 1 for TradeEqt
After=network.target redis.service

[Service]
Type=simple
User=ubuntu
Group=ubuntu
Environment=RAILS_ENV=production
Environment=RACK_ENV=production
WorkingDirectory=/var/www/trade_eqt/current
ExecStart=/bin/bash -lc 'source /etc/profile.d/rvm.sh && bundle exec ruby bin/zerodha_ws --batch=1'
Restart=always
RestartSec=10
StandardOutput=journal
StandardError=journal
SyslogIdentifier=zerodha-ws-1

[Install]
WantedBy=multi-user.target
```

#### /etc/systemd/system/zerodha-ws-2.service

```ini
[Unit]
Description=Zerodha WebSocket Connection Manager Batch 2 for TradeEqt
After=network.target redis.service

[Service]
Type=simple
User=ubuntu
Group=ubuntu
Environment=RAILS_ENV=production
Environment=RACK_ENV=production
WorkingDirectory=/var/www/trade_eqt/current
ExecStart=/bin/bash -lc 'source /etc/profile.d/rvm.sh && bundle exec ruby bin/zerodha_ws --batch=2'
Restart=always
RestartSec=10
StandardOutput=journal
StandardError=journal
SyslogIdentifier=zerodha-ws-2

[Install]
WantedBy=multi-user.target
```

#### /etc/systemd/system/tick-stream-consumer.service

```ini
[Unit]
Description=Tick Stream Consumer for TradeEqt
After=network.target redis.service

[Service]
Type=simple
User=ubuntu
Group=ubuntu
Environment=RAILS_ENV=production
Environment=RACK_ENV=production
WorkingDirectory=/var/www/trade_eqt/current
ExecStart=/bin/bash -lc 'source /etc/profile.d/rvm.sh && bundle exec ruby bin/tick_stream_consumer'
Restart=always
RestartSec=10
StandardOutput=journal
StandardError=journal
SyslogIdentifier=tick-stream-consumer

[Install]
WantedBy=multi-user.target
```

#### Enable Instance C Services

```bash
sudo systemctl daemon-reload
sudo systemctl enable sidekiq-market-data sidekiq-candle-sync zerodha-ws-1 zerodha-ws-2 tick-stream-consumer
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

### Instance A — `/var/www/trade_eqt/shared/.env`

```bash
RAILS_ENV=production
RACK_ENV=production
DATABASE_HOST=<INSTANCE_B_PRIVATE_IP>
DATABASE_PORT=5432
DATABASE_USERNAME=<db_user>
DATABASE_PASSWORD=<db_password>
REDIS_URL=redis://:password@127.0.0.1:6379/0
SIDEKIQ_REDIS_URL=redis://:password@127.0.0.1:6379/1
REDIS_WS_URL=redis://:password@127.0.0.1:6379/2
# REDIS_STREAM_URL not set — defaults to REDIS_URL (local)
SECRET_KEY_BASE=<generate with: rails secret>
```

### Instance C — `/var/www/trade_eqt/shared/.env`

```bash
RAILS_ENV=production
RACK_ENV=production
DATABASE_HOST=<INSTANCE_B_PRIVATE_IP>
DATABASE_PORT=5432
DATABASE_USERNAME=<db_user>
DATABASE_PASSWORD=<db_password>
# Remote: Instance A Redis for app cache, LTP, Sidekiq, WS coordination
REDIS_URL=redis://:password@<INSTANCE_A_PRIVATE_IP>:6379/0
SIDEKIQ_REDIS_URL=redis://:password@<INSTANCE_A_PRIVATE_IP>:6379/1
REDIS_WS_URL=redis://:password@<INSTANCE_A_PRIVATE_IP>:6379/2
# Local: Instance C Redis for tick streams and in-flight candle aggregation
REDIS_STREAM_URL=redis://localhost:6379/0
SECRET_KEY_BASE=<same as Instance A>
```

### Upload Credentials (both instances)

```bash
# On each server as ubuntu user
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

Capistrano deploys code to both Instance A and Instance C:

```bash
bundle exec cap production deploy
```

### 2. Setup Database (First Time Only)

SSH into Instance A and run:

```bash
cd /var/www/trade_eqt/current
RAILS_ENV=production bundle exec rails db:create db:migrate db:seed
```

### 3. Start Instance A Services

```bash
sudo systemctl start puma sidekiq-default
```

### 4. Start Instance C Services

```bash
sudo systemctl start sidekiq-market-data sidekiq-candle-sync zerodha-ws-1 zerodha-ws-2 tick-stream-consumer
```

### 5. Verify Service Status

On Instance A:
```bash
sudo systemctl status puma sidekiq-default
```

On Instance C:
```bash
sudo systemctl status sidekiq-market-data sidekiq-candle-sync zerodha-ws-1 zerodha-ws-2 tick-stream-consumer
```

## Subsequent Deployments

```bash
bundle exec cap production deploy
```

Capistrano will automatically:
- Pull latest code to both instances
- Install dependencies on both instances
- Run migrations (Instance A only, via :db role)
- Compile assets
- Restart Puma on Instance A (auto hook)

To also restart market data services after deploy, uncomment in `deploy.rb`:
```ruby
after "deploy:publishing", "deploy:restart_market_data_services"
```

## Troubleshooting

### View Service Logs

Instance A:
```bash
sudo journalctl -u puma -f
sudo journalctl -u sidekiq-default -f
```

Instance C:
```bash
sudo journalctl -u sidekiq-market-data -f
sudo journalctl -u sidekiq-candle-sync -f
sudo journalctl -u zerodha-ws-1 -f
sudo journalctl -u zerodha-ws-2 -f
sudo journalctl -u tick-stream-consumer -f
```

### Restart Services

Instance A:
```bash
sudo systemctl restart puma sidekiq-default
# Or via Capistrano:
bundle exec cap production deploy:restart_trading_services
```

Instance C:
```bash
sudo systemctl restart sidekiq-market-data sidekiq-candle-sync zerodha-ws-1 zerodha-ws-2 tick-stream-consumer
# Or via Capistrano:
bundle exec cap production deploy:restart_market_data_services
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

**Instance A:**
1. Visit https://rails-zero.in — should show the application
2. Services running: `sudo systemctl status puma sidekiq-default`
3. Nginx serving static assets: view page source and check CSS/JS loads
4. SSL certificate valid
5. Redis accessible: `redis-cli -a <password> ping`
6. Database connection: `RAILS_ENV=production bundle exec rails console` → `ActiveRecord::Base.connection.active?`
7. Sidekiq processing `default` queue: visit `/sidekiq`

**Instance C:**
1. Services running: `sudo systemctl status sidekiq-market-data sidekiq-candle-sync zerodha-ws-1 zerodha-ws-2 tick-stream-consumer`
2. Local Redis: `redis-cli ping`
3. Remote Redis (Instance A): `redis-cli -h <INSTANCE_A_IP> -a <password> ping`
4. WebSocket connections: `sudo journalctl -u zerodha-ws-1 -f`
5. Tick stream flowing: `redis-cli xlen stream:ticks` (local Redis)
6. LTP being written: `redis-cli -h <INSTANCE_A_IP> -a <password> get "ltp:1"` (remote Redis)
7. Sidekiq processing `market_data` + `candle_sync` queues

## Production Maintenance

### Restarting Services

```bash
# All services via Capistrano
bundle exec cap production deploy:restart_all_services

# Instance-specific
bundle exec cap production deploy:restart_trading_services
bundle exec cap production deploy:restart_market_data_services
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
