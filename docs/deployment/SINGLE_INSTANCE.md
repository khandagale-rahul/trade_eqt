# Single Instance Deployment Guide

**Resources:** 4GB RAM, 2 core CPU (minimum) — 8GB recommended for comfortable headroom

This guide consolidates all three roles (Trading Engine, Market Data Engine, PostgreSQL) onto a single Lightsail instance.

## Services Overview

| Service | Command | Concurrency |
|---------|---------|-------------|
| **web** (Puma) | `bundle exec puma -C config/puma.rb` | 2 workers, 3 threads |
| **sidekiq-default** | `bundle exec sidekiq -q default -c 1` | 1 worker |
| **sidekiq-order-processing** | `bundle exec sidekiq -q order_processing -c 2` | 2 workers |
| **sidekiq-strategy-execution** | `bundle exec sidekiq -q strategy_execution -c 2` | 2 workers |
| **sidekiq-candle-sync** | `bundle exec sidekiq -q candle_sync -c 1` | 1 worker |
| **sidekiq-market-data** | `bundle exec sidekiq -q market_data -c 5` | 5 workers |
| **zerodha-ws-1** | `bundle exec ruby bin/zerodha_ws --batch=1` | 1 process |
| **zerodha-ws-2** | `bundle exec ruby bin/zerodha_ws --batch=2` | 1 process |
| **tick-stream-consumer** | `bundle exec ruby bin/tick_stream_consumer` | 1 process |

**Total processes:** 9 (Puma + 5 Sidekiq + 2 WebSocket + 1 Stream Consumer)

### Queue → Job Mapping

| Queue | Jobs |
|-------|------|
| `default` | `Logs::RotateJob`, `Notifications::Telegram::SendJob` |
| `order_processing` | `Orders::EntryExecutionJob`, `Orders::ExitExecutionJob`, `Orders::ProcessPostbackJob`, `Orders::SyncTradesJob` |
| `strategy_execution` | `Strategies::ScheduleExecutionJob`, `Strategies::ScanEntryRuleJob`, `Strategies::ScanExitRuleJob` |
| `market_data` | `MarketData::DailyInstrumentDetailImportJob`, `MarketData::Websocket::StartJob`, `StopJob`, `HealthCheckJob`, `RestartJob`, `MarketData::Timeframe::Flush5mJob`, `Build15mJob`, `BuildDailyJob`, `MarketData::Maintenance::TrimTickStreamJob` |
| `candle_sync` | `MarketData::SyncHistoricalCandleJob` (rate-limited, intentionally single-threaded for Zerodha API) |

## Infrastructure

- **Nginx** — reverse proxy with SSL (Let's Encrypt)
- **PostgreSQL** — local database server
- **Redis** — single server, 3 databases:
  - DB 0: App cache, LTP storage, tick streams (`stream:ticks`), in-flight candle hashes (`candle:5m:*`)
  - DB 1: Sidekiq jobs, cron, unique locks
  - DB 2: WebSocket coordination (commands, heartbeats, status)
- **Domain:** rails-zero.in

## Server Prerequisites

### 1. Install Ruby 4.0.1 via RVM (system-wide)

```bash
sudo apt-get install software-properties-common
sudo apt-add-repository -y ppa:rael-gc/rvm
sudo apt-get update
sudo apt-get install rvm

sudo usermod -a -G rvm $USER

# Reload shell or login again, then:
rvm install 4.0.1
rvm use 4.0.1 --default
gem install bundler
```

### 2. Install PostgreSQL

```bash
sudo apt-get update
sudo apt-get install -y postgresql postgresql-contrib libpq-dev
sudo systemctl enable postgresql
sudo systemctl start postgresql
```

#### Create Database User

```bash
sudo -u postgres psql
```

```sql
CREATE USER <db_user> WITH PASSWORD '<db_password>';
ALTER USER <db_user> CREATEDB;
\q
```

#### Create Production Database

```bash
sudo -u postgres createdb trade_eqt_production -O <db_user>
```

No remote access configuration needed — PostgreSQL only accepts local connections (default `listen_addresses = 'localhost'`).

### 3. Install Redis

```bash
sudo apt-get install -y redis-server
sudo systemctl enable redis-server
sudo systemctl start redis-server
```

Redis is local-only (default `bind 127.0.0.1` is fine). No password needed for localhost-only access.

### 4. Install MongoDB

```bash
sudo apt-get install gnupg curl
curl -fsSL https://www.mongodb.org/static/pgp/server-8.0.asc | \
   sudo gpg -o /usr/share/keyrings/mongodb-server-8.0.gpg \
   --dearmor
echo "deb [ arch=amd64,arm64 signed-by=/usr/share/keyrings/mongodb-server-8.0.gpg ] https://repo.mongodb.org/apt/ubuntu noble/mongodb-org/8.0 multiverse" | sudo tee /etc/apt/sources.list.d/mongodb-org-8.0.list
sudo apt-get update
sudo apt-get install -y mongodb-org

sudo systemctl enable mongod
sudo systemctl start mongod
```

### 5. Install Nginx + Certbot

```bash
sudo apt-get install -y nginx certbot python3-certbot-nginx
sudo systemctl enable nginx
sudo systemctl start nginx
```

### 6. Setup SSH & Deploy Directory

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

Create all files in `/etc/systemd/system/`.

### /etc/systemd/system/puma.service

```ini
[Unit]
Description=Puma HTTP Server for TradeEqt
After=network.target

[Service]
Type=notify
User=ubuntu
Group=ubuntu
Environment=APP_HOST=rails-zero.in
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

### /etc/systemd/system/sidekiq-candle-sync.service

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

### /etc/systemd/system/sidekiq-market-data.service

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
ExecStart=/bin/bash -lc 'source /etc/profile.d/rvm.sh && bundle exec sidekiq -q market_data -c 5'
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

### /etc/systemd/system/zerodha-ws-1.service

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

### /etc/systemd/system/zerodha-ws-2.service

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

### /etc/systemd/system/tick-stream-consumer.service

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

### Enable All Services

```bash
sudo systemctl daemon-reload
sudo systemctl enable puma \
  sidekiq-default sidekiq-order-processing sidekiq-strategy-execution \
  sidekiq-candle-sync sidekiq-market-data \
  zerodha-ws-1 zerodha-ws-2 tick-stream-consumer
```

## Nginx Configuration

### /etc/nginx/sites-available/trade_eqt (initial HTTP-only config)

Start with HTTP-only so nginx can start before SSL certificates exist. Certbot will add the SSL configuration automatically.

```nginx
upstream puma_trade_eqt {
  server unix:///var/www/trade_eqt/shared/tmp/sockets/puma.sock fail_timeout=0;
}

server {
  listen 80;
  listen [::]:80;
  server_name rails-zero.in www.rails-zero.in;

  root /var/www/trade_eqt/current/public;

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

Certbot will obtain the certificate and automatically modify the nginx config to add the HTTPS server block, SSL directives, and HTTP-to-HTTPS redirect.

```bash
sudo certbot --nginx -d rails-zero.in -d www.rails-zero.in
```

Verify the final config after certbot:
```bash
sudo nginx -t
sudo systemctl reload nginx
```

## Environment Configuration

### /var/www/trade_eqt/shared/.env

```bash
RAILS_ENV=production
RACK_ENV=production

# PostgreSQL (local)
DATABASE_HOST=localhost
DATABASE_PORT=5432
DATABASE_USERNAME=<db_user>
DATABASE_PASSWORD=<db_password>

# Redis (all local, single server, 3 databases)
REDIS_URL=redis://127.0.0.1:6379/0
SIDEKIQ_REDIS_URL=redis://127.0.0.1:6379/1
REDIS_STREAM_URL=redis://127.0.0.1:6379/0
REDIS_WS_URL=redis://127.0.0.1:6379/2

SECRET_KEY_BASE=<generate with: rails secret>
```

### Add database.yml
```bash
mkdir -p /var/www/trade_eqt/shared/config
nano /var/www/trade_eqt/shared/config/database.yml
```
add following
```
production:
  primary:
    url: postgresql://<user-name>:<password>@<IP>:5432/trade_eqt_production
  cache:
    adapter: sqlite3
    database: storage/production_cache.sqlite3
    migrations_paths: db/cache_migrate
  queue:
    adapter: sqlite3
    database: storage/production_queue.sqlite3
    migrations_paths: db/queue_migrate
  cable:
    adapter: sqlite3
    database: storage/production_cable.sqlite3
    migrations_paths: db/cable_migrate
```


### Upload Credentials

```bash
mkdir -p /var/www/trade_eqt/shared/config/credentials
# From local machine:
scp config/credentials/production.key ubuntu@<INSTANCE_IP>:/var/www/trade_eqt/shared/config/credentials/
scp config/credentials/production.yml.enc ubuntu@<INSTANCE_IP>:/var/www/trade_eqt/shared/config/credentials/
```

## First Deployment

### 1. Configure Capistrano

Edit `config/deploy/production.rb` — single server with all roles:

```ruby
server "<INSTANCE_IP>", user: "ubuntu", roles: %w[app web market_data db]
```

### 2. Deploy Code

```bash
# From local machine
bundle exec cap production deploy
```

### 3. Setup Database (first time only)

SSH into the instance:
```bash
cd /var/www/trade_eqt/current
RAILS_ENV=production bundle exec rails db:migrate db:seed
```

### 4. Start All Services

```bash
sudo systemctl start puma \
  sidekiq-default sidekiq-order-processing sidekiq-strategy-execution \
  sidekiq-candle-sync sidekiq-market-data \
  zerodha-ws-1 zerodha-ws-2 tick-stream-consumer
```

## Database Backups

### Manual Backup

```bash
pg_dump -U <db_user> trade_eqt_production > backup_$(date +%Y%m%d).sql
```

### Automated Daily Backup

```bash
sudo mkdir -p /var/backups/postgresql
sudo chown postgres:postgres /var/backups/postgresql
```

Create `/usr/local/bin/pg_backup.sh`:
```bash
#!/bin/bash
BACKUP_DIR=/var/backups/postgresql
DAYS_TO_KEEP=7

pg_dump -U postgres trade_eqt_production | gzip > "$BACKUP_DIR/trade_eqt_$(date +%Y%m%d_%H%M%S).sql.gz"

# Remove backups older than $DAYS_TO_KEEP days
find "$BACKUP_DIR" -name "trade_eqt_*.sql.gz" -mtime +$DAYS_TO_KEEP -delete
```

```bash
sudo chmod +x /usr/local/bin/pg_backup.sh

# Add to crontab (daily at 2 AM)
sudo crontab -u postgres -e
# Add: 0 2 * * * /usr/local/bin/pg_backup.sh
```

### Restore from Backup

```bash
gunzip -c backup_file.sql.gz | psql -U <db_user> trade_eqt_production
```

## Memory Budget (4GB RAM)

| Process | Estimated Memory |
|---------|-----------------|
| OS + system | ~300 MB |
| PostgreSQL | ~300 MB |
| Redis (single server, 3 DBs) | ~250 MB |
| Nginx | ~20 MB |
| Puma (2 workers, 3 threads) | ~400 MB |
| Sidekiq default (-c 1) | ~150 MB |
| Sidekiq order-processing (-c 2) | ~200 MB |
| Sidekiq strategy-execution (-c 2) | ~200 MB |
| Sidekiq candle-sync (-c 1) | ~150 MB |
| Sidekiq market-data (-c 5) | ~350 MB |
| zerodha-ws-1 | ~100 MB |
| zerodha-ws-2 | ~100 MB |
| tick-stream-consumer | ~150 MB |
| **Total** | **~2,670 MB** |

Headroom: ~1,330 MB available for spikes on a 4GB instance.

## Operations

### Restart All Services

```bash
sudo systemctl restart puma \
  sidekiq-default sidekiq-order-processing sidekiq-strategy-execution \
  sidekiq-candle-sync sidekiq-market-data \
  zerodha-ws-1 zerodha-ws-2 tick-stream-consumer
```

### Check All Service Status

```bash
sudo systemctl status puma \
  sidekiq-default sidekiq-order-processing sidekiq-strategy-execution \
  sidekiq-candle-sync sidekiq-market-data \
  zerodha-ws-1 zerodha-ws-2 tick-stream-consumer
```

### View Logs

```bash
# Systemd journals
sudo journalctl -u puma -f
sudo journalctl -u sidekiq-default -f
sudo journalctl -u sidekiq-order-processing -f
sudo journalctl -u sidekiq-strategy-execution -f
sudo journalctl -u sidekiq-candle-sync -f
sudo journalctl -u sidekiq-market-data -f
sudo journalctl -u zerodha-ws-1 -f
sudo journalctl -u zerodha-ws-2 -f
sudo journalctl -u tick-stream-consumer -f

# Rails logs
tail -f /var/www/trade_eqt/current/log/production.log

# Nginx logs
sudo tail -f /var/log/nginx/error.log
sudo tail -f /var/log/nginx/access.log

# Sidekiq job logs
tail -f /var/www/trade_eqt/current/log/sidekiq/*.log

# Service logs (zerodha_ws, tick_stream_consumer)
tail -f /var/www/trade_eqt/current/log/services/*.log

# PostgreSQL logs
sudo tail -f /var/log/postgresql/postgresql-*-main.log
```

### Monitor Tick Stream

```bash
# Stream length (should grow during market hours)
redis-cli xlen stream:ticks

# Watch tick rate
watch -n 1 'redis-cli xlen stream:ticks'

# Check in-flight candle hashes
redis-cli keys 'candle:5m:*' | wc -l
```

### WebSocket Health

```bash
# Check WS status (Redis DB 2)
redis-cli -n 2 get "zerodha:ws1:running"
redis-cli -n 2 get "zerodha:ws1:heartbeat"
redis-cli -n 2 get "zerodha:ws2:running"
redis-cli -n 2 get "zerodha:ws2:heartbeat"
```

### Monitor Database

```bash
# Connection count
sudo -u postgres psql -c "SELECT count(*) FROM pg_stat_activity WHERE datname = 'trade_eqt_production';"

# Database size
sudo -u postgres psql -c "SELECT pg_size_pretty(pg_database_size('trade_eqt_production'));"

# Largest tables
sudo -u postgres psql -d trade_eqt_production -c "
SELECT relname AS table,
       pg_size_pretty(pg_total_relation_size(relid)) AS total_size
FROM pg_catalog.pg_statio_user_tables
ORDER BY pg_total_relation_size(relid) DESC
LIMIT 10;"
```

## Verification Checklist

1. Visit https://rails-zero.in — application loads
2. SSL certificate valid (green padlock)
3. All 9 services running (see "Check All Service Status" above)
4. PostgreSQL: `sudo systemctl status postgresql`
5. Redis: `redis-cli ping`
6. Database connection: `RAILS_ENV=production bundle exec rails console` → `ActiveRecord::Base.connection.active?`
7. Sidekiq queues visible at `/sidekiq` — 5 queues active (default, order_processing, strategy_execution, market_data, candle_sync)
8. Cron jobs registered: check Sidekiq-Cron UI
9. WebSocket connections active: `sudo journalctl -u zerodha-ws-1 --since "5 min ago"`
10. Tick stream flowing (during market hours): `redis-cli xlen stream:ticks` (should be > 0)
11. Backups configured: `ls -la /var/backups/postgresql/`

## Rollback

```bash
bundle exec cap production deploy:rollback
# Then restart all services:
sudo systemctl restart puma \
  sidekiq-default sidekiq-order-processing sidekiq-strategy-execution \
  sidekiq-candle-sync sidekiq-market-data \
  zerodha-ws-1 zerodha-ws-2 tick-stream-consumer
```

## Network Requirements

The instance needs outbound access to:
- **Zerodha API**: `wss://ws.kite.trade` (WebSocket), `https://api.kite.trade` (REST)
- **GitHub**: `github.com` port 22 (for Capistrano deploys)

Inbound:
- TCP 80, 443 (HTTP/HTTPS via Nginx)
- TCP 22 (SSH)
