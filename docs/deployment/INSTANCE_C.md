# Instance C — PostgreSQL Database Deployment Guide

**Resources:** Dedicated database instance

## Services Overview

| Service | Purpose |
|---------|---------|
| **PostgreSQL** | Primary database for TradeEqt (all application data) |

## Server Prerequisites

### 1. Install PostgreSQL

```bash
sudo apt-get update
sudo apt-get install -y postgresql postgresql-contrib libpq-dev
sudo systemctl enable postgresql
sudo systemctl start postgresql
```

### 2. Configure PostgreSQL for Remote Access

#### Create Database User

```bash
sudo -u postgres psql
```

```sql
CREATE USER <db_user> WITH PASSWORD '<db_password>';
ALTER USER <db_user> CREATEDB;
```

#### Allow Remote Connections

Edit `/etc/postgresql/*/main/postgresql.conf`:
```
listen_addresses = 'localhost,<INSTANCE_C_PRIVATE_IP>'
```

Edit `/etc/postgresql/*/main/pg_hba.conf` — add these lines:
```
# Instance A (Trading Engine)
host    trade_eqt_production    <db_user>    <INSTANCE_A_PRIVATE_IP>/32    scram-sha-256

# Instance B (Market Data Engine)
host    trade_eqt_production    <db_user>    <INSTANCE_B_PRIVATE_IP>/32    scram-sha-256
```

```bash
sudo systemctl restart postgresql
```

**Security Group:** Allow inbound TCP 5432 from Instance A and Instance B private IPs only.

### 3. Create Production Database

```bash
sudo -u postgres createdb trade_eqt_production -O <db_user>
```

## First Setup

After deploying code to Instance A (see INSTANCE_A.md), run migrations from Instance A:

```bash
# SSH into Instance A
cd /var/www/trade_eqt/current
RAILS_ENV=production bundle exec rails db:migrate db:seed
```

## Backups

### Manual Backup

```bash
# From Instance A (connects to Instance C)
pg_dump -U <db_user> -h <INSTANCE_C_PRIVATE_IP> trade_eqt_production > backup_$(date +%Y%m%d).sql
```

### Automated Daily Backup (on Instance C)

```bash
# Create backup script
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
# From Instance A
gunzip -c backup_file.sql.gz | psql -U <db_user> -h <INSTANCE_C_PRIVATE_IP> trade_eqt_production
```

## Operations

### Check PostgreSQL Status

```bash
sudo systemctl status postgresql
```

### View Logs

```bash
sudo tail -f /var/log/postgresql/postgresql-*-main.log
```

### Monitor Connections

```bash
sudo -u postgres psql -c "SELECT count(*) FROM pg_stat_activity WHERE datname = 'trade_eqt_production';"
sudo -u postgres psql -c "SELECT client_addr, state, query_start FROM pg_stat_activity WHERE datname = 'trade_eqt_production';"
```

### Database Size

```bash
sudo -u postgres psql -c "SELECT pg_size_pretty(pg_database_size('trade_eqt_production'));"
```

### Table Sizes

```bash
sudo -u postgres psql -d trade_eqt_production -c "
SELECT relname AS table,
       pg_size_pretty(pg_total_relation_size(relid)) AS total_size
FROM pg_catalog.pg_statio_user_tables
ORDER BY pg_total_relation_size(relid) DESC
LIMIT 10;"
```

## Verification Checklist

1. PostgreSQL running: `sudo systemctl status postgresql`
2. Remote access from Instance A: `psql -U <db_user> -h <INSTANCE_C_PRIVATE_IP> -d trade_eqt_production -c "SELECT 1;"`
3. Remote access from Instance B: same command from Instance B
4. Security group allows only Instance A and Instance B on port 5432
5. Backups running: `ls -la /var/backups/postgresql/`

## Network Requirements

Instance C needs:
- **Inbound** from Instance A (private IP): TCP 5432 (PostgreSQL)
- **Inbound** from Instance B (private IP): TCP 5432 (PostgreSQL)
- No outbound connections required to other instances
