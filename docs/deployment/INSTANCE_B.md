# Instance B — Market Data Engine Deployment Guide

**Resources:** 2GB RAM, 2 core CPU

## Services Overview

| Service | Command | Concurrency |
|---------|---------|-------------|
| **zerodha-ws-1** | `bundle exec ruby bin/zerodha_ws --batch=1` | 1 process |
| **zerodha-ws-2** | `bundle exec ruby bin/zerodha_ws --batch=2` | 1 process |
| **tick-stream-consumer** | `bundle exec ruby bin/tick_stream_consumer` | 1 process |
| **sidekiq-candle-sync** | `bundle exec sidekiq -q candle_sync -c 1` | 1 worker |
| **sidekiq-market-data** | `bundle exec sidekiq -q market_data -c 5` | 5 workers |

**Total processes:** 5

### Queue → Job Mapping

| Queue | Jobs |
|-------|------|
| `market_data` | `MarketData::DailyInstrumentDetailImportJob`, `MarketData::Websocket::StartJob`, `StopJob`, `HealthCheckJob`, `RestartJob`, `MarketData::Timeframe::Flush5mJob`, `Build15mJob`, `BuildDailyJob`, `MarketData::Maintenance::TrimTickStreamJob` |
| `candle_sync` | `MarketData::SyncHistoricalCandleJob` (rate-limited, intentionally single-threaded for Zerodha API) |

### Non-Sidekiq Processes

| Process | Purpose |
|---------|---------|
| **zerodha-ws-1/2** | Supervisor processes managing WebSocket connections to Zerodha. Subscribe to instrument batches, receive ticks, write to Redis Stream. |
| **tick-stream-consumer** | Reads from Redis Stream (`stream:ticks`) using consumer group pattern, aggregates ticks into 5-minute OHLC candles via Lua scripts. |

## Infrastructure

- **Redis (local)** — 2 databases:
  - DB 0: tick streams (`stream:ticks`), in-flight candle hashes (`candle:5m:*`)
  - DB 1: WebSocket coordination (commands, heartbeats, status)
- **Redis (remote, Instance A)** — Sidekiq jobs (DB 1), LTP writes (DB 0)
- No Nginx needed on this instance
- No PostgreSQL needed locally (connects to Instance C)

### Redis Topology

```
Instance B (local Redis)                    Instance A (remote Redis)
├── DB 0: stream:ticks                      ├── DB 0: ltp:{id}, app cache
│   ├── candle:5m:{instrument_id}:{bucket}  └── DB 1: Sidekiq jobs, cron, unique locks
│   └── (tick aggregation scratch space)
└── DB 1: zerodha:ws{N}:command/running/heartbeat
```

**Key env variables:**
- `REDIS_STREAM_URL=redis://localhost:6379/0` — tick streams and candle aggregation use local Redis
- `REDIS_WS_URL=redis://localhost:6379/1` — WebSocket coordination uses local Redis

Both avoid network round-trips to Instance A for high-frequency read/write operations.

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

### 2. Install PostgreSQL Client

No local PostgreSQL server needed — only the client library for connecting to Instance A.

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

Redis is local-only (default `bind 127.0.0.1` is fine). No password needed.

### 4. Setup SSH & Deploy Directory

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
ssh-keygen -t ed25519 -C "ubuntu@instance-b"
# Add ~/.ssh/id_ed25519.pub to GitHub as a deploy key
```

## Systemd Service Files

Create all files in `/etc/systemd/system/` on Instance B.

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

### Enable Services

```bash
sudo systemctl daemon-reload
sudo systemctl enable zerodha-ws-1 zerodha-ws-2 tick-stream-consumer sidekiq-candle-sync sidekiq-market-data
```

## Environment Configuration

### /var/www/trade_eqt/shared/.env

```bash
RAILS_ENV=production
RACK_ENV=production

# PostgreSQL (remote, Instance C)
DATABASE_HOST=<INSTANCE_C_PRIVATE_IP>
DATABASE_PORT=5432
DATABASE_USERNAME=ubuntu
DATABASE_PASSWORD=<db_password>

# Remote: Instance A Redis for app cache, LTP, Sidekiq
REDIS_URL=redis://:password@<INSTANCE_A_PRIVATE_IP>:6379/0
SIDEKIQ_REDIS_URL=redis://:password@<INSTANCE_A_PRIVATE_IP>:6379/1

# Local: Instance B Redis (no network overhead)
REDIS_STREAM_URL=redis://localhost:6379/0
REDIS_WS_URL=redis://localhost:6379/1

SECRET_KEY_BASE=<same as Instance A>
```

### Upload Credentials

```bash
mkdir -p /var/www/trade_eqt/shared/config/credentials
# From local machine:
scp config/credentials/production.key ubuntu@<INSTANCE_B_IP>:/var/www/trade_eqt/shared/config/credentials/
scp config/credentials/production.yml.enc ubuntu@<INSTANCE_B_IP>:/var/www/trade_eqt/shared/config/credentials/
```

## First Deployment

### 1. Enable Instance B in Capistrano

Edit `config/deploy/production.rb` and uncomment the Instance B server line:

```ruby
server "INSTANCE_B_IP", user: "ubuntu", roles: %w[market_data]
```

### 2. Deploy Code

```bash
# From local machine — deploys to both Instance A and Instance B
bundle exec cap production deploy
```

### 3. Start Services

SSH into Instance B:
```bash
sudo systemctl start zerodha-ws-1 zerodha-ws-2 tick-stream-consumer sidekiq-candle-sync sidekiq-market-data
```

### 4. Enable Auto-Restart on Deploy

Uncomment in `config/deploy.rb`:
```ruby
after "deploy:publishing", "deploy:restart_market_data_services"
```

## Memory Budget (2GB RAM)

| Process | Estimated Memory |
|---------|-----------------|
| Redis (local) | ~100 MB |
| zerodha-ws-1 | ~100 MB |
| zerodha-ws-2 | ~100 MB |
| tick-stream-consumer | ~150 MB |
| Sidekiq candle-sync (-c 1) | ~150 MB |
| Sidekiq market-data (-c 5) | ~350 MB |
| OS + system | ~300 MB |
| **Total** | **~1,250 MB** |

Headroom: ~750 MB available for spikes and tick data buffering.

## Operations

### Restart Services

```bash
# All Instance B services
sudo systemctl restart zerodha-ws-1 zerodha-ws-2 tick-stream-consumer sidekiq-candle-sync sidekiq-market-data

# Or via Capistrano (from local)
bundle exec cap production deploy:restart_market_data_services

# Individual
sudo systemctl restart zerodha-ws-1
sudo systemctl restart zerodha-ws-2
sudo systemctl restart tick-stream-consumer
sudo systemctl restart sidekiq-candle-sync
sudo systemctl restart sidekiq-market-data
```

### View Logs

```bash
# Systemd journals
sudo journalctl -u zerodha-ws-1 -f
sudo journalctl -u zerodha-ws-2 -f
sudo journalctl -u tick-stream-consumer -f
sudo journalctl -u sidekiq-candle-sync -f
sudo journalctl -u sidekiq-market-data -f

# Rails logs
tail -f /var/www/trade_eqt/current/log/production.log

# Sidekiq job logs
tail -f /var/www/trade_eqt/current/log/sidekiq/*.log

# Service logs (zerodha_ws, tick_stream_consumer)
tail -f /var/www/trade_eqt/current/log/services/*.log
```

### Check Service Status

```bash
sudo systemctl status zerodha-ws-1 zerodha-ws-2 tick-stream-consumer sidekiq-candle-sync sidekiq-market-data
```

### Monitor Tick Stream

```bash
# Stream length (should grow during market hours)
redis-cli xlen stream:ticks

# Watch tick rate
watch -n 1 'redis-cli xlen stream:ticks'

# Check in-flight candle hashes
redis-cli keys 'candle:5m:*' | wc -l

# Verify LTP writes to Instance A Redis
redis-cli -h <INSTANCE_A_PRIVATE_IP> -a <password> get "ltp:1"
```

### WebSocket Health

```bash
# Check WS status (local Redis DB 1)
redis-cli -n 1 get "zerodha:ws1:running"
redis-cli -n 1 get "zerodha:ws1:heartbeat"
redis-cli -n 1 get "zerodha:ws2:running"
redis-cli -n 1 get "zerodha:ws2:heartbeat"
```

## Verification Checklist

1. All 5 services running: `sudo systemctl status zerodha-ws-1 zerodha-ws-2 tick-stream-consumer sidekiq-candle-sync sidekiq-market-data`
2. Local Redis: `redis-cli ping` (DB 0: tick streams, DB 1: WS coordination)
3. Remote Redis (Instance A): `redis-cli -h <INSTANCE_A_IP> -a <password> ping` (DB 0: LTP/cache, DB 1: Sidekiq)
4. WebSocket connections active: `sudo journalctl -u zerodha-ws-1 --since "5 min ago"`
5. Tick stream flowing (during market hours): `redis-cli xlen stream:ticks` (should be > 0)
6. LTP being written to Instance A: `redis-cli -h <INSTANCE_A_IP> -a <password> get "ltp:1"`
7. Sidekiq queues active: `market_data` and `candle_sync` processing (check via Sidekiq UI on Instance A)
8. Candle flush working: check for recent `instruments_historical_candles` records in database

## Rollback

```bash
bundle exec cap production deploy:rollback
# Then restart services on Instance B:
sudo systemctl restart zerodha-ws-1 zerodha-ws-2 tick-stream-consumer sidekiq-candle-sync sidekiq-market-data
```

## Network Requirements

Instance B needs outbound access to:
- **Instance A** (private IP): Redis on port 6379
- **Instance C** (private IP): PostgreSQL on port 5432
- **Zerodha API**: `wss://ws.kite.trade` (WebSocket), `https://api.kite.trade` (REST)
- **GitHub**: `github.com` port 22 (for Capistrano deploys)

Instance A security group must allow inbound from Instance B:
- TCP 6379 (Redis)

Instance C security group must allow inbound from Instance A and Instance B:
- TCP 5432 (PostgreSQL)
