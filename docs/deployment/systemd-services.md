# Systemd Service Files for TradeEqt

These service files should be created in `/etc/systemd/system/` on your production server.

**Important**: These files are configured for RVM installed at `/usr/share/rvm`

## Installation Instructions

```bash
# After creating all service files in /etc/systemd/system/:
sudo systemctl daemon-reload
sudo systemctl enable puma sidekiq-candle-sync sidekiq-default zerodha-ws-1 zerodha-ws-2 tick-stream-consumer

# Services will be started automatically by Capistrano on deployment
```

---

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

## 2. /etc/systemd/system/sidekiq-candle-sync.service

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

## 3. /etc/systemd/system/sidekiq-default.service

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
ExecStart=/bin/bash -lc 'source /usr/share/rvm/scripts/rvm && cd /var/www/trade_eqt/current && bundle exec sidekiq -q default -c 10'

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

## 4. /etc/systemd/system/zerodha-ws-1.service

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

## 5. /etc/systemd/system/zerodha-ws-2.service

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

## 6. /etc/systemd/system/tick-stream-consumer.service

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

### View service logs
```bash
sudo journalctl -u puma -f
sudo journalctl -u sidekiq-default -f
sudo journalctl -u sidekiq-candle-sync -f
sudo journalctl -u zerodha-ws-1 -f
sudo journalctl -u zerodha-ws-2 -f
sudo journalctl -u tick-stream-consumer -f
```

### Restart services
```bash
sudo systemctl restart puma
sudo systemctl restart sidekiq-default
sudo systemctl restart sidekiq-candle-sync
sudo systemctl restart zerodha-ws-1
sudo systemctl restart zerodha-ws-2
sudo systemctl restart tick-stream-consumer
```

### Check service status
```bash
sudo systemctl status puma
sudo systemctl status sidekiq-default
sudo systemctl status sidekiq-candle-sync
sudo systemctl status zerodha-ws-1
sudo systemctl status zerodha-ws-2
sudo systemctl status tick-stream-consumer
```

### View all TradeEqt services at once
```bash
systemctl list-units --type=service | grep -E "puma|sidekiq|zerodha|tick-stream"
```
