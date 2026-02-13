# Systemd Service Files for TradeEqt

Multi-instance deployment. Service files are split between Instance A (Trading Engine) and Instance C (Market Data Engine).

**Important**: These files are configured for RVM installed at `/usr/share/rvm`

## Installation Instructions

```bash
# Instance A (Trading Engine):
sudo systemctl daemon-reload
sudo systemctl enable puma sidekiq-default

# Instance C (Market Data Engine):
sudo systemctl daemon-reload
sudo systemctl enable sidekiq-market-data sidekiq-candle-sync zerodha-ws-1 zerodha-ws-2 tick-stream-consumer
```

---

# Instance A (Trading Engine)

## 1. /etc/systemd/system/puma.service

```ini
[Unit]
Description=Puma HTTP Server for TradeEqt
After=network.target

[Service]
Type=notify

# User and group under which the service will run
User=deploy
Group=deploy

# The environment file with variables
Environment=RAILS_ENV=production
Environment=RACK_ENV=production

# Working directory
WorkingDirectory=/var/www/trade_eqt/current

# Load RVM environment (using /usr/share/rvm)
ExecStart=/bin/bash -lc 'source /usr/share/rvm/scripts/rvm && cd /var/www/trade_eqt/current && bundle exec puma -C /var/www/trade_eqt/current/config/puma.rb'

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

---

## 2. /etc/systemd/system/sidekiq-default.service

```ini
[Unit]
Description=Sidekiq Default Worker for TradeEqt
After=network.target redis.service

[Service]
Type=simple

# User and group
User=deploy
Group=deploy

# The environment
Environment=RAILS_ENV=production
Environment=RACK_ENV=production

# Working directory
WorkingDirectory=/var/www/trade_eqt/current

# Load RVM and start Sidekiq (using /usr/share/rvm)
ExecStart=/bin/bash -lc 'source /usr/share/rvm/scripts/rvm && cd /var/www/trade_eqt/current && bundle exec sidekiq -q default -c 5'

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

---

---

# Instance C (Market Data Engine)

## 3. /etc/systemd/system/sidekiq-market-data.service

```ini
[Unit]
Description=Sidekiq Market Data Worker for TradeEqt
After=network.target redis.service

[Service]
Type=simple

# User and group
User=deploy
Group=deploy

# The environment
Environment=RAILS_ENV=production
Environment=RACK_ENV=production

# Working directory
WorkingDirectory=/var/www/trade_eqt/current

# Load RVM and start Sidekiq (using /usr/share/rvm)
ExecStart=/bin/bash -lc 'source /usr/share/rvm/scripts/rvm && cd /var/www/trade_eqt/current && bundle exec sidekiq -q market_data -c 3'

# Restart policy
Restart=always
RestartSec=10

# Output to syslog
StandardOutput=journal
StandardError=journal
SyslogIdentifier=sidekiq-market-data

# Graceful shutdown
TimeoutStopSec=30
KillMode=process

[Install]
WantedBy=multi-user.target
```

---

## 4. /etc/systemd/system/sidekiq-candle-sync.service

```ini
[Unit]
Description=Sidekiq Candle Sync Worker for TradeEqt
After=network.target redis.service

[Service]
Type=simple

# User and group
User=deploy
Group=deploy

# The environment
Environment=RAILS_ENV=production
Environment=RACK_ENV=production

# Working directory
WorkingDirectory=/var/www/trade_eqt/current

# Load RVM and start Sidekiq (using /usr/share/rvm)
ExecStart=/bin/bash -lc 'source /usr/share/rvm/scripts/rvm && cd /var/www/trade_eqt/current && bundle exec sidekiq -q candle_sync -c 1'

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

---

## 5. /etc/systemd/system/zerodha-ws-1.service

```ini
[Unit]
Description=Zerodha WebSocket Connection Manager Batch 1 for TradeEqt
After=network.target redis.service

[Service]
Type=simple

# User and group
User=deploy
Group=deploy

# The environment
Environment=RAILS_ENV=production
Environment=RACK_ENV=production

# Working directory
WorkingDirectory=/var/www/trade_eqt/current

# Load RVM and start WebSocket supervisor (using /usr/share/rvm)
ExecStart=/bin/bash -lc 'source /usr/share/rvm/scripts/rvm && cd /var/www/trade_eqt/current && bundle exec ruby bin/zerodha_ws --batch=1'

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

---

## 6. /etc/systemd/system/zerodha-ws-2.service

```ini
[Unit]
Description=Zerodha WebSocket Connection Manager Batch 2 for TradeEqt
After=network.target redis.service

[Service]
Type=simple

# User and group
User=deploy
Group=deploy

# The environment
Environment=RAILS_ENV=production
Environment=RACK_ENV=production

# Working directory
WorkingDirectory=/var/www/trade_eqt/current

# Load RVM and start WebSocket supervisor (using /usr/share/rvm)
ExecStart=/bin/bash -lc 'source /usr/share/rvm/scripts/rvm && cd /var/www/trade_eqt/current && bundle exec ruby bin/zerodha_ws --batch=2'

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

---

## 7. /etc/systemd/system/tick-stream-consumer.service

```ini
[Unit]
Description=Tick Stream Consumer for TradeEqt
After=network.target redis.service

[Service]
Type=simple

# User and group
User=deploy
Group=deploy

# The environment
Environment=RAILS_ENV=production
Environment=RACK_ENV=production

# Working directory
WorkingDirectory=/var/www/trade_eqt/current

# Load RVM and start consumer (using /usr/share/rvm)
ExecStart=/bin/bash -lc 'source /usr/share/rvm/scripts/rvm && cd /var/www/trade_eqt/current && bundle exec ruby bin/tick_stream_consumer'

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

---

## Usage

### Instance A — View service logs
```bash
sudo journalctl -u puma -f
sudo journalctl -u sidekiq-default -f
```

### Instance C — View service logs
```bash
sudo journalctl -u sidekiq-market-data -f
sudo journalctl -u sidekiq-candle-sync -f
sudo journalctl -u zerodha-ws-1 -f
sudo journalctl -u zerodha-ws-2 -f
sudo journalctl -u tick-stream-consumer -f
```

### Restart services
```bash
# Instance A
sudo systemctl restart puma sidekiq-default

# Instance C
sudo systemctl restart sidekiq-market-data sidekiq-candle-sync zerodha-ws-1 zerodha-ws-2 tick-stream-consumer
```

### Check service status
```bash
# Instance A
sudo systemctl status puma sidekiq-default

# Instance C
sudo systemctl status sidekiq-market-data sidekiq-candle-sync zerodha-ws-1 zerodha-ws-2 tick-stream-consumer
```

### View all TradeEqt services at once
```bash
systemctl list-units --type=service | grep -E "puma|sidekiq|zerodha|tick-stream"
```
