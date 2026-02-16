# Instance A — Trading Engine Deployment Guide

**Resources:** 2GB RAM, 2 core CPU

## Services Overview

| Service | Command | Concurrency |
|---------|---------|-------------|
| **web** (Puma) | `bundle exec puma -C config/puma.rb` | 1 worker, 3 threads |
| **sidekiq-default** | `bundle exec sidekiq -q default -c 1` | 1 worker |
| **sidekiq-order-processing** | `bundle exec sidekiq -q order_processing -c 2` | 2 workers |
| **sidekiq-strategy-execution** | `bundle exec sidekiq -q strategy_execution -c 2` | 2 workers |

**Total processes:** 4 (Puma + 3 Sidekiq)

### Queue → Job Mapping

| Queue | Jobs |
|-------|------|
| `default` | `Logs::RotateJob`, `Notifications::Telegram::SendJob` |
| `order_processing` | `Orders::StrategyExecutionJob`, `Orders::ProcessPostbackJob`, `Orders::SyncTradesJob` |
| `strategy_execution` | `Strategies::ScheduleExecutionJob`, `Strategies::ScanEntryRuleJob`, `Strategies::ScanExitRuleJob` |

## Infrastructure

- **Nginx** — reverse proxy with SSL (Let's Encrypt)
- **Redis** — 3 databases:
  - DB 0 (`REDIS_URL`): App cache, LTP storage
  - DB 1 (`SIDEKIQ_REDIS_URL`): Sidekiq jobs, cron, unique locks
  - DB 2 (`REDIS_WS_URL`): WebSocket coordination (commands, heartbeats, status)
- **PostgreSQL** — primary database
- **Domain:** rails-zero.in

## Server Prerequisites

### 1. Install Ruby 3.4.5 via RVM (system-wide)

```bash
curl -sSL https://get.rvm.io | sudo bash -s stable
sudo usermod -aG rvm ubuntu
# Reload shell or login again, then:
rvm install 3.4.5
rvm use 3.4.5 --default
gem install bundler
```

### 2. Install PostgreSQL

```bash
sudo apt-get update
sudo apt-get install -y postgresql postgresql-contrib libpq-dev
sudo systemctl enable postgresql
sudo systemctl start postgresql

# Create database user
sudo -u postgres createuser -s ubuntu
sudo -u postgres psql -c "ALTER USER ubuntu WITH PASSWORD '<db_password>';"
```

### 3. Install Redis

```bash
sudo apt-get install -y redis-server
sudo systemctl enable redis-server
sudo systemctl start redis-server
```

#### Configure Redis for remote access (Instance B)

Edit `/etc/redis/redis.conf`:
```
bind 127.0.0.1 <INSTANCE_A_PRIVATE_IP>
requirepass <strong-redis-password>
```

```bash
sudo systemctl restart redis-server
```

**Security Group:** Allow inbound TCP 6379 from Instance B private IP only.

### 4. Install Nginx + Certbot

```bash
sudo apt-get install -y nginx certbot python3-certbot-nginx
sudo systemctl enable nginx
sudo systemctl start nginx
```

### 5. Setup SSH & Deploy Directory

```bash
# SSH key for deploy user
sudo usermod -aG sudo ubuntu
mkdir -p ~/.ssh
chmod 700 ~/.ssh
# Add your public key to ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys

# Deploy directory
sudo mkdir -p /var/www/trade_eqt
sudo chown ubuntu:ubuntu /var/www/trade_eqt

# GitHub deploy key
ssh-keygen -t ed25519 -C "ubuntu@rails-zero.in"
# Add ~/.ssh/id_ed25519.pub to GitHub as a deploy key
```

## Systemd Service Files

Create all files in `/etc/systemd/system/` on Instance A.

### /etc/systemd/system/puma.service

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

### /etc/systemd/system/sidekiq-default.service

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
ExecStart=/bin/bash -lc 'source /etc/profile.d/rvm.sh && bundle exec sidekiq -q default -c 1'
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

### /etc/systemd/system/sidekiq-order-processing.service

```ini
[Unit]
Description=Sidekiq Order Processing Worker for TradeEqt
After=network.target redis.service

[Service]
Type=simple
User=ubuntu
Group=ubuntu
Environment=RAILS_ENV=production
Environment=RACK_ENV=production
WorkingDirectory=/var/www/trade_eqt/current
ExecStart=/bin/bash -lc 'source /etc/profile.d/rvm.sh && bundle exec sidekiq -q order_processing -c 2'
Restart=always
RestartSec=10
StandardOutput=journal
StandardError=journal
SyslogIdentifier=sidekiq-order-processing
TimeoutStopSec=30
KillMode=process

[Install]
WantedBy=multi-user.target
```

### /etc/systemd/system/sidekiq-strategy-execution.service

```ini
[Unit]
Description=Sidekiq Strategy Execution Worker for TradeEqt
After=network.target redis.service

[Service]
Type=simple
User=ubuntu
Group=ubuntu
Environment=RAILS_ENV=production
Environment=RACK_ENV=production
WorkingDirectory=/var/www/trade_eqt/current
ExecStart=/bin/bash -lc 'source /etc/profile.d/rvm.sh && bundle exec sidekiq -q strategy_execution -c 2'
Restart=always
RestartSec=10
StandardOutput=journal
StandardError=journal
SyslogIdentifier=sidekiq-strategy-execution
TimeoutStopSec=30
KillMode=process

[Install]
WantedBy=multi-user.target
```

### Enable Services

```bash
sudo systemctl daemon-reload
sudo systemctl enable puma sidekiq-default sidekiq-order-processing sidekiq-strategy-execution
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

  root /var/www/trade_eqt/current/public;

  ssl_certificate /etc/letsencrypt/live/rails-zero.in/fullchain.pem;
  ssl_certificate_key /etc/letsencrypt/live/rails-zero.in/privkey.pem;

  ssl_protocols TLSv1.2 TLSv1.3;
  ssl_prefer_server_ciphers on;
  ssl_ciphers 'ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:DHE-RSA-AES128-GCM-SHA256:DHE-RSA-AES256-GCM-SHA384';
  ssl_session_cache shared:SSL:10m;
  ssl_session_timeout 10m;
  ssl_session_tickets off;

  add_header X-Frame-Options "SAMEORIGIN" always;
  add_header X-Content-Type-Options "nosniff" always;
  add_header X-XSS-Protection "1; mode=block" always;

  client_max_body_size 100M;

  try_files $uri/index.html $uri @puma;

  location = /up {
    access_log off;
    return 200 "OK\n";
    add_header Content-Type text/plain;
  }

  location @puma {
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header X-Forwarded-Ssl on;
    proxy_set_header X-Forwarded-Port $server_port;
    proxy_set_header X-Forwarded-Host $host;
    proxy_set_header Host $http_host;
    proxy_redirect off;
    proxy_pass http://puma_trade_eqt;

    proxy_http_version 1.1;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection "upgrade";
  }

  location ~* ^/assets/ {
    gzip_static on;
    expires max;
    add_header Cache-Control public;
  }

  error_page 500 502 503 504 /500.html;
  location = /500.html {
    root /var/www/trade_eqt/current/public;
  }
}
```

### Enable Nginx Site

```bash
sudo ln -s /etc/nginx/sites-available/trade_eqt /etc/nginx/sites-enabled/
sudo rm /etc/nginx/sites-enabled/default
sudo nginx -t
sudo systemctl reload nginx
```

### SSL Certificate

```bash
sudo certbot --nginx -d rails-zero.in -d www.rails-zero.in
```

## Environment Configuration

### /var/www/trade_eqt/shared/.env

```bash
RAILS_ENV=production
RACK_ENV=production

# PostgreSQL (local)
DATABASE_HOST=127.0.0.1
DATABASE_PORT=5432
DATABASE_USERNAME=ubuntu
DATABASE_PASSWORD=<db_password>

# Redis (local, 3 databases)
REDIS_URL=redis://:password@127.0.0.1:6379/0
SIDEKIQ_REDIS_URL=redis://:password@127.0.0.1:6379/1
REDIS_WS_URL=redis://:password@127.0.0.1:6379/2
# REDIS_STREAM_URL not set — defaults to REDIS_URL (local)

SECRET_KEY_BASE=<generate with: rails secret>
```

### Upload Credentials

```bash
mkdir -p /var/www/trade_eqt/shared/config/credentials
# From local machine:
scp config/credentials/production.key ubuntu@<INSTANCE_A_IP>:/var/www/trade_eqt/shared/config/credentials/
scp config/credentials/production.yml.enc ubuntu@<INSTANCE_A_IP>:/var/www/trade_eqt/shared/config/credentials/
```

## First Deployment

### 1. Deploy Code

```bash
# From local machine
bundle exec cap production deploy
```

### 2. Setup Database (first time only)

SSH into Instance A:
```bash
cd /var/www/trade_eqt/current
RAILS_ENV=production bundle exec rails db:create db:migrate db:seed
```

### 3. Start Services

```bash
sudo systemctl start puma sidekiq-default sidekiq-order-processing sidekiq-strategy-execution
```

## Memory Budget (2GB RAM)

| Process | Estimated Memory |
|---------|-----------------|
| PostgreSQL | ~200 MB |
| Redis | ~100 MB |
| Nginx | ~20 MB |
| Puma (1 worker, 3 threads) | ~300 MB |
| Sidekiq default (-c 1) | ~150 MB |
| Sidekiq order-processing (-c 2) | ~200 MB |
| Sidekiq strategy-execution (-c 2) | ~200 MB |
| OS + system | ~300 MB |
| **Total** | **~1,470 MB** |

Headroom: ~530 MB available for spikes.

## Operations

### Restart Services

```bash
# All Instance A services
sudo systemctl restart puma sidekiq-default sidekiq-order-processing sidekiq-strategy-execution

# Or via Capistrano (from local)
bundle exec cap production deploy:restart_trading_services

# Individual
sudo systemctl restart puma
sudo systemctl restart sidekiq-default
sudo systemctl restart sidekiq-order-processing
sudo systemctl restart sidekiq-strategy-execution
```

### View Logs

```bash
# Systemd journals
sudo journalctl -u puma -f
sudo journalctl -u sidekiq-default -f
sudo journalctl -u sidekiq-order-processing -f
sudo journalctl -u sidekiq-strategy-execution -f

# Rails logs
tail -f /var/www/trade_eqt/current/log/production.log

# Nginx logs
sudo tail -f /var/log/nginx/error.log
sudo tail -f /var/log/nginx/access.log

# Sidekiq job logs
tail -f /var/www/trade_eqt/current/log/sidekiq/*.log
```

### Check Service Status

```bash
sudo systemctl status puma sidekiq-default sidekiq-order-processing sidekiq-strategy-execution
```

### Database Backup

```bash
pg_dump -U ubuntu -h 127.0.0.1 trade_eqt_production > backup_$(date +%Y%m%d).sql
```

## Verification Checklist

1. Visit https://rails-zero.in — application loads
2. SSL certificate valid (green padlock)
3. All 4 services running: `sudo systemctl status puma sidekiq-default sidekiq-order-processing sidekiq-strategy-execution`
4. Redis accessible: `redis-cli -a <password> ping`
5. Database connection: `RAILS_ENV=production bundle exec rails console` → `ActiveRecord::Base.connection.active?`
6. Sidekiq queues visible at `/sidekiq` — 3 queues active (default, order_processing, strategy_execution)
7. Cron jobs registered: check Sidekiq-Cron UI

## Rollback

```bash
bundle exec cap production deploy:rollback
# Then restart services:
sudo systemctl restart puma sidekiq-default sidekiq-order-processing sidekiq-strategy-execution
```
