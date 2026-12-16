# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

TradeEqt is a Rails-based equity trading strategy execution platform that integrates with the Zerodha broker API. It enables users to create screeners, define trading strategies with entry/exit rules, and execute them automatically based on real-time market data.

**Tech Stack:**
- Ruby 4.0.1
- Rails 8.1.2
- PostgreSQL
- Redis (caching, Sidekiq, WebSocket coordination, Redis Streams)
- Sidekiq (background jobs + cron)
- WebSocket (real-time market data)
- HAML views
- RSpec + FactoryBot

## Development Commands

### Starting the Application
```bash
bin/dev                          # Start all processes (web, 2x sidekiq, 2x zerodha_ws, tick_stream_consumer)
bin/rails server                 # Start web server only
bundle exec sidekiq -q default -c 10        # Default job queue (10 concurrent workers)
bundle exec sidekiq -q candle_sync -c 1     # Candle sync queue (1 worker, rate-limited)
```

### Database
```bash
bin/rails db:migrate             # Run pending migrations
bin/rails db:schema:load         # Load schema (faster than running all migrations)
bin/rails db:seed                # Load seed data
bin/rails erd                    # Generate ERD diagram (outputs to erd.pdf)
```

### Testing
```bash
bundle exec rspec                      # Run all tests
bundle exec rspec spec/models          # Run model tests
bundle exec rspec spec/path/to/file.rb # Run single test file
bundle exec rspec spec/path/to/file.rb:42  # Run test at specific line
```

### Code Quality
```bash
bundle exec rubocop              # Run linter (Omakase Ruby style)
bundle exec rubocop -a           # Auto-fix violations
bin/brakeman                     # Security scan (Rails vulnerabilities)
bin/importmap audit              # Check for vulnerable JS dependencies
bin/ci                           # Run full CI pipeline (setup, rubocop, importmap audit, brakeman, rspec, db:seed:replant)
```

## Module Documentation

Detailed documentation for individual modules lives in `docs/modules/`:

- **Auth**: `docs/modules/auth.md` — Email/password sign-in, Google OAuth, session management, password reset, registration
- **Plans**: `docs/modules/plans.md` — Pricing tiers, subscription lifecycle, feature gating (Plannable concern)
- **Orders**: `docs/modules/orders.md` — Order lifecycle, broker execution, stop-loss, trailing SL, simulation fills, status sync
- **Strategies**: `docs/modules/strategies.md` — Strategy state machine, daily execution scheduling, entry/exit rule scanning
- **Screeners**: `docs/modules/screeners.md` — Instrument filters using the Rules DSL, screener-to-strategy linking
- **Rule Engine**: `docs/modules/rule_engine.md` — DSL pipeline (Parser → Validator → Compiler → Executor), indicator system
- **Instruments**: `docs/modules/instruments.md` — Instrument import, exchange/broker data, historical candles
- **Real-Time Data Pipeline**: `docs/modules/realtime_data_pipeline.md` — WebSocket → Redis Stream → candle aggregation flow
- **Candle Aggregation**: `docs/modules/candle_aggregation.md` — 5m flush, 15m/day aggregation, historical data sync
- **Notifications**: `docs/modules/notifications.md` — STI notification model, Telegram delivery, order/rule alert dispatch
- **Backtests**: `docs/modules/backtests.md` — Historical simulation engine, bar-by-bar replay, SL/TSL logic, trade recording, summary statistics

### v2 Rebuild (Rails + Go split) — design docs

Forward-looking architecture for splitting the monolith into a Rails control plane + a Go trading/data plane:

- **v2 Architecture**: `docs/architecture/v2-rails-go-split.md` — Service boundaries, one Postgres (two schemas) data ownership, three-channel comms (localhost REST commands + Redis Streams events + Rails read-only connection to `trade.*` views), Go `trade-engine` internals, caching, best practices, risks
- **v2 Build Phases**: `docs/architecture/v2-build-phases.md` — Self-contained per-phase build briefs (usable in a Claude session) with exit gates, the Rails code each phase ports from, sequencing rationale, and Go learning checkpoints

## Architecture

### Core Domain Models

**Instruments**: Financial instruments (stocks, futures, options). One record per `(isin, exchange)`. Broker and exchange data are stored directly on the `instruments` table (`zerodha_token`, `exchange_token`, `lot_size`, `tick_size`, `exchange`). Related table:
- `instruments_historical_candles`: OHLCV data at various intervals

**Screeners**: User-defined filters to identify instruments based on technical/fundamental criteria. Contains `raw_rules` field with custom DSL.

**Strategies**: Trading strategies with entry/exit rules. Uses AASM state machine (draft → simulation/live → inactive). Two modes:
- Screener-based: Runs screener at specified time, applies entry rules to results
- Custom: Uses pre-execution rule to identify instruments dynamically

**Rule Executions**: Tracks execution of rules (pre-scan, entry, exit) with polymorphic `source` association and instrument relationships.

### Domain Layer (`app/domain/`)

Domain services are organized into two top-level namespaces. Autoloaded via `config/initializers/zeitwerk.rb`.

- **TradingEngine/** (`app/domain/trading_engine/`):
  - `CandleLoader`: Loads and caches candle data for analysis
  - `Rules::Parser`: Parses rule DSL syntax
  - `Rules::Compiler`: Compiles parsed rules into executable format
  - `Rules::Validator`: Validates rule correctness
  - `Rules::Executor`: Executes rules against market data
  - `Rules::Evaluation`: Orchestrates rule evaluation across instruments (Parser → Validator → Compiler → Executor)
  - `Rules::ValidationError`: Custom error class for rule validation
  - `TechnicalIndicators::Registry`: Auto-discovers indicator classes from `app/domain/trading_engine/technical_indicators/`
  - `TechnicalIndicators::Base`: Base class for all indicators
  - `TechnicalIndicators::{Close,Open,High,Low,Ltp,CurrentTime,ParseTime}`: Built-in indicators
  - Add new indicators by creating a class inheriting from `TradingEngine::TechnicalIndicators::Base`

- **MarketData/** (`app/domain/market_data/`):
  - `Core::StreamProducer`: Writes ticks to Redis Stream
  - `Core::StreamConsumer`: Consumes ticks from Redis Stream for aggregation
  - `Brokers::Zerodha::Websocket::ConnectionManager`: Manages WebSocket lifecycle
  - `Brokers::Zerodha::Websocket::EstablishConnection`: WebSocket connection setup
  - `Brokers::Zerodha::Tick::TickManager`: Processes incoming tick messages
  - `Brokers::Zerodha::Tick::Parser`: Parses binary tick format
  - `Brokers::Zerodha::Tick::Aggregator`: Aggregates ticks into candles

### Service Layer (`app/services/`)

Remaining services in `app/services/`:

- **Instruments/**: Instrument data management
  - `ImportService`: Coordinates instrument imports
  - `Imports::Broker::ZerodhaService`: Fetches instrument list from Zerodha
  - `Imports::Exchange::{Nse,Bse}Service`: Processes exchange-specific data
  - `HistoricalCandles::ZerodhaImportService`: Imports historical OHLCV data

- **Zerodha/**: Broker API integration
  - `ApiService`: HTTP API client for Zerodha REST endpoints
  - `OauthService`: OAuth 2.0 flow for authorization

- **Notifications/**: User notification system
  - `DispatchService`: Routes notifications to appropriate channels (currently Telegram)
  - `Telegram::ApiService`: HTTP client for Telegram Bot API (sendMessage, webhooks)
  - `Telegram::WebhookHandler`: Processes incoming Telegram webhook events

### Background Job System

Sidekiq jobs in `app/sidekiq/`:

- **MarketData::DailyInstrumentDetailImportJob**: Cron job to refresh instrument data daily
- **MarketData::Maintenance::TrimTickStreamJob**: Cron job to clean up old tick data from Redis Stream
- **Strategies/**: Strategy execution jobs
  - `ScheduleExecutionJob`: Creates daily execution records for deployed strategies
  - `ScanEntryRuleJob`: Evaluates entry rules against strategy instruments
  - `ScanExitRuleJob`: Evaluates exit rules against strategy instruments
- **MarketData/**: Market data processing jobs
  - `SyncHistoricalCandleJob`: Syncs historical candle data from broker API
  - `Timeframe::Flush5mJob`: Persists aggregated 5-minute candles from Redis to database
  - `Timeframe::BuildDailyJob`: Aggregates 5-minute candles into day candles
  - `Timeframe::Build15mJob`: Aggregates 5-minute candles into 15-minute candles
- **Websocket/**: WebSocket management jobs
  - `StartJob`, `StopJob`, `HealthCheckJob`, `RestartJob`
- **Notifications/**: Notification delivery jobs
  - `Telegram::SendJob`: Sends notifications via Telegram Bot API
- **Orders/**: Order lifecycle jobs
  - `EntryExecutionJob`, `ExitExecutionJob`: Create and place entry/exit orders
  - `CreateStopLossJob`: Places SL order after entry fill
  - `AdjustExitQuantityJob`: Adjusts SL quantity as partial fills arrive; seeds trailing HWM in Redis
  - `TrailingStopLossJob`: Moves SL trigger as price moves favourably (cron, every 1 min, 09-15 IST)
  - `SyncFromBrokerJob`: Polls broker for all active orders (cron, every 1 min, 09-15:30 IST)
  - `ProcessPostbackJob`, `SyncTradesJob`, `CancelParentEntryJob`, `CancelOrphanedSlJob`
  - `Simulation::CheckSlTriggersJob`: Simulation-only cron — checks LTP against SL trigger prices and fills SL orders locally (every 1 min, 09-15 IST)

Cron jobs configured in `config/schedule.yml` (Sidekiq-Cron settings in `config/initializers/sidekiq-cron.rb`).

**Sidekiq Queues:**

- `default` (1 worker): General-purpose jobs
- `order_processing` (2 workers): All `Orders::*` jobs
- `strategy_execution` (2 workers): `Strategies::*` jobs
- `market_data` (5 workers): Market data processing jobs
- `candle_sync` (1 worker): `MarketData::SyncHistoricalCandleJob` only — intentionally single-threaded due to Zerodha API rate limits

**Cron Namespaces:** `default` and `maintenance`. Jobs in `config/schedule.yml` with `namespace: maintenance` (e.g., `MarketData::Maintenance::TrimTickStreamJob`, `Logs::RotateJob`) won't appear in the default Sidekiq-Cron UI tab.

### Real-Time Data Pipeline

**WebSocket Architecture:**
1. **zerodha_ws** processes (bin/zerodha_ws): Supervisors that manage WebSocket connections to Zerodha. Multiple batches run in parallel (`zerodha_ws_1`, `zerodha_ws_2` in Procfile.dev) for subscribing to different instrument sets. Coordinated via Redis keys:
   - `zerodha:ws{N}:command`: Control commands (start/stop/restart)
   - `zerodha:ws{N}:running`: Status flag
   - `zerodha:ws{N}:heartbeat`: Connection health check

2. **Tick Stream Producer**: WebSocket handler writes received ticks to Redis Stream (`stream:ticks`)

3. **Tick Stream Consumer** (bin/tick_stream_consumer): Reads from Redis Stream using consumer group pattern, aggregates ticks into candles

**Redis Streams Setup:**
- Stream: `stream:ticks`
- Consumer Group: `candle_group`
- Initialized in `config/initializers/redis_streams.rb`

### Redis Usage

Four Redis databases accessed via `TradeEqt` class methods (defined in `config/initializers/connection_pool_redis.rb`):

| Method | DB | ENV var | Purpose |
|--------|-----|---------|---------|
| `TradeEqt.redis` | 0 | `REDIS_URL` | App caching, LTP prices, trailing HWM (pool: 10) |
| *(Sidekiq)* | 1 | `SIDEKIQ_REDIS_URL` | Sidekiq job queue and unique locks |
| `TradeEqt.redis_stream` | 2 | `REDIS_STREAM_URL` | Tick streams and candle aggregation (pool: 5) |
| `TradeEqt.redis_ws` | 3 | `REDIS_WS_URL` | WebSocket coordination (pool: 3) |

**Key namespaces:**
- `ltp:{instrument_id}`: Last traded price, written by `LtpAggregator`, read by order creators and trailing SL job
- `trailing_sl:hwm:{order_id}`: High-water mark for trailing SL (8h TTL, seeded on SL placement, updated every minute by `TrailingStopLossJob`)

### State Machines (AASM)

**Strategy** model uses AASM for status workflow:
- States: `draft` (initial), `simulation`, `live`, `inactive`
- Events: `go_simulation` (draft/inactive/live → simulation), `go_live` (draft/inactive/simulation → live), `deactivate` (simulation/live → inactive)
- `active_mode?` returns true for `simulation` or `live`

**Notification** model uses AASM for delivery status:
- States: `pending` (initial), `sent`
- Events: `mark_as_sent` (pending → sent)

### Logging

Per-job and per-service structured logging via two concerns:

- **JobLoggable** (Sidekiq jobs): Writes to `log/sidekiq/{job_name}.log`. Use `log_job_start`, `log_job_end`, `log_job_error` helpers. Format: `[timestamp] [JobName] [severity] [JID:xxx] message | key=value`
- **ServiceLoggable** (bin scripts like `zerodha_ws`): Writes to `log/services/{service_name}.log`. Use `log_info`, `log_warn`, `log_error` helpers. Format: `[timestamp] [ServiceName] [severity] [PID:xxx] message | key=value`

Logs are viewable and downloadable via the admin UI at `/admin/logs` (two tabs: job / service). `Logs::RotateJob` rotates them daily at 08:00.

### Error Tracking

Sentry integration configured in `config/initializers/sentry.rb` for both Rails and Sidekiq.

### MongoDB

`ApiLog` model uses Mongoid (not PostgreSQL). Stores incoming and outgoing API call logs with auto-expiry (error: 90 days, warn: 60 days, info: 30 days). Accessible via admin UI at `/admin/api_logs`.

## Key Conventions

### Namespaced Models
Models use namespace modules for organization:
- `Instruments::HistoricalCandle`
- `Strategies::Execution`
- `RuleExecutions::Instrument`
- `Orders::StatusHistory`
- `MarketIndices::Instrument`

Module files (e.g., `app/models/instruments.rb`) exist alongside namespaced directories.

### Service Objects
Service objects typically follow the pattern:
- Class method `call` as entry point
- Initialize with required parameters
- Private methods for implementation
- Return value or raise exception on error

### Testing Libraries
RSpec, FactoryBot, Faker, WebMock, Capybara, shoulda-matchers, rspec-sidekiq

### Testing Notes
- `TradingDay.open?` gates whether `ScheduleExecutionJob` actually enqueues entry/exit scans. Seed or create `TradingDay` records in tests that exercise strategy execution.
- `ApiConfiguration` encrypts `api_key`, `api_secret`, `access_token` — use factories rather than setting raw values.
- `Rack::Attack` has a localhost safelist active in development, so rate limits won't fire locally unless you disable it.
- `bin/ci` uses Rails 8's `ActiveSupport::ContinuousIntegration` (configured in `config/ci.rb`), which stops on first failure by default.

## Environment Variables

**Required:**
- Database: `DATABASE_URL` or standard `DB_*` variables
- Redis: `REDIS_URL` (db-0), `SIDEKIQ_REDIS_URL` (db-1), `REDIS_STREAM_URL` (db-2), `REDIS_WS_URL` (db-3)
- Zerodha API: Configure via UI in `api_configurations` table

**Optional:**
- `SENTRY_DSN`: Error tracking
- `PORT`: Web server port (default: 3000)
- Telegram: Configured via `Rails.application.credentials.dig(:telegram, :bot_token)`
- MongoDB: `MONGODB_URL` (for ApiLog; defaults to localhost)

## Deployment

Uses Kamal for containerized deployment. Configuration in `.kamal/` directory.

```bash
bin/kamal deploy         # Deploy to production
bin/kamal app logs       # View application logs
```

## Performance Monitoring

- **rails_performance** (enabled in development and production): Access at `/rails/performance`
- **rack-mini-profiler** (development only): Inline performance metrics
- **bullet** (development only): Detects N+1 queries and unused eager loading

## Rules DSL

Screeners and strategies use a custom DSL for defining trading rules. The DSL is processed through: `Parser` → `Validator` → `Compiler` → `Executor`.

**Syntax examples:**
```ruby
close('day', 1) > 100                    # Close price of previous day candle > 100
close('day', 0) > open('day', 0)         # Current day close > open (green candle)
high('5minute', 1) > high('5minute', 2)        # Higher high pattern
ltp() > close('day', 1)                  # Last traded price above previous close
current_time() > parse_time(9, 30)       # After 9:30 AM
```

**Allowed operators:** `<`, `>`, `<=`, `>=`, `==`, `!=`, `&&`, `||`, `+`, `-`, `*`, `/`, `%`

**Allowed intervals:** `day` `5minute` `15minute`

### if/elsif/else

Rules support conditional branching. The result of whichever branch is taken becomes the rule's result. If the condition is false and there is no `else`, the rule evaluates to `false` (instrument not selected).

```ruby
# Simple if — only checks the inner rule when condition is met
if ltp() > close('day', 1)
  ltp() > close('day', 1) * 1.02
end

# if/else — one branch always fires
if ltp() > close('day', 1)
  ltp() > close('day', 1) * 1.02
else
  ltp() < close('day', 1) * 0.98
end

# if/elsif/else — multiple conditions checked in sequence
if close('day', 0) > 200
  close('day', 0) > close('day', 1) * 1.05
elsif close('day', 0) > 100
  close('day', 0) > close('day', 1) * 1.02
else
  close('day', 0) > close('day', 1)
end
```

**Constraints:**
- Each branch body must contain exactly **one** expression. Multiple expressions in a branch raise a parse error.
- The `if`/`elsif` condition must be a comparison or logical expression (`<`, `>`, `<=`, `>=`, `==`, `!=`, `&&`, `||`). Arithmetic expressions (e.g. `ltp() + 100`) are not valid conditions and will fail validation.

### Variable assignments

Variables can be assigned at the top level to avoid repeating indicator calls:

```ruby
prev_close = close('day', 1)
prev_close > 100 && prev_close < 200
```

**Constraints:** assignments allowed at top level and inside if/elsif/else branches; not inside arbitrary expressions (e.g. `(x = ...) > 100`); each block must end with a boolean expression; variables must be defined before use; names cannot conflict with indicator names or Ruby keywords.

**Adding new indicators:** Create a class in `app/domain/trading_engine/technical_indicators/` inheriting from `TradingEngine::TechnicalIndicators::Base` with a `value(*args)` method. It will be auto-discovered by `TradingEngine::TechnicalIndicators::Registry`.

**Note on candle data:** The `CandleLoader` requires at least `(max_offset + 1)` candles per instrument. When using offset 0 in rules like `close('day', 0)`, the system still loads a minimum of 2 candles to ensure data availability.
