# Candle Aggregation & Persistence Module

Flushes real-time 5-minute candles from Redis to PostgreSQL, aggregates higher timeframes (15m, day), and syncs historical data from broker API.

## Data Flow

```
Redis Hash (candle:5m:{id}:{bucket})
    ↓ MarketData::Timeframe::Flush5mJob (every 1 min)
DB: instruments_historical_candles (5minute interval)
    ↓ MarketData::Timeframe::BuildDailyJob (always)
DB: instruments_historical_candles (day interval)
    ↓ MarketData::Timeframe::Build15mJob (always)
DB: instruments_historical_candles (15minute interval)
    ↓ MarketData::SyncHistoricalCandleJob (hourly + post-market)
DB: corrected candles from broker API
```

## Background Jobs

### MarketData::Timeframe::Flush5mJob (`app/sidekiq/market_data/timeframe/flush_5m_job.rb`)
- **Queue**: market_data | **Lock**: until_executed, 4min timeout
- **Cron**: `*/1 9-15 * * *`
- **Gate**: `TradingDay.active?`
- **Logic**:
  1. Calculates bucket for 1 minute ago: `(1.minute.ago.to_i / 300) * 300`
  2. Scans Redis keys: `candle:5m:*:{bucket}`
  3. Extracts instrument ID from key, OHLC from each Redis hash (o, h, l, c fields)
  4. Upserts to `Instruments::HistoricalCandle` with `unique_by: [:instrument_id, :interval, :timestamp]`
- **Triggers aggregation jobs**:
  - Always: `MarketData::Timeframe::BuildDailyJob`
  - Always: `MarketData::Timeframe::Build15mJob`
  - At minute == 0 (hourly): `MarketData::SyncHistoricalCandleJob` with from_timestamp=9:15 AM

### MarketData::Timeframe::BuildDailyJob (`app/sidekiq/market_data/timeframe/build_daily_job.rb`)
- **Queue**: default | **Lock**: until_executed, 4min timeout
- **Called by**: Flush5mJob on every run
- **Logic**:
  1. Finds instruments with 5minute candles since 9:15 AM today
  2. Single query for aggregates (max high, min low, sum volume, first/last timestamps)
  3. Batch-fetches first/last candles for open/close prices
  4. Upserts day candles with unique_by constraint

### MarketData::Timeframe::Build15mJob (`app/sidekiq/market_data/timeframe/build_15m_job.rb`)
- **Queue**: default | **Lock**: until_executed, 5min timeout
- **Called by**: Flush5mJob on every run
- **Logic**:
  1. Calculates 15-minute bucket: `bucket_start = Time.current.beginning_of_minute - 15.minutes`
  2. Identifies 3 required 5-minute timestamps: `[bucket_start, +5min, +10min]`
  3. Only processes instruments with all 3 candles present:
     ```ruby
     .group(:instrument_id).having("COUNT(DISTINCT timestamp) = 3")
     ```
  4. Aggregates: open=first, high=max, low=min, close=last, volume=sum
  5. Upserts with unique_by constraint

### MarketData::SyncHistoricalCandleJob (`app/sidekiq/market_data/sync_historical_candle_job.rb`)
- **Queue**: `candle_sync` (single worker — rate-limited)
- **Lock**: until_executed, 30min timeout
- **Cron**: `0 16 * * *` (post-market), also triggered hourly by Flush5mJob
- **Parameters**: optional `from_timestamp`, `to_timestamp` (defaults: 9:15 AM → now)
- **Gate**: `TradingDay.open?`, date range max 30 days
- **Logic**:
  1. Iterates `Instrument.available_for_trading` in batches of 100
  2. Syncs intervals: `["5minute", "15minute", "day"]`
  3. Batches API calls by 3 (`API_RATE_LIMIT`) with 1-second minimum interval
  4. Uses `Brokers::Registry` to resolve import service class for the configured broker

## Services

### TradingEngine::CandleLoader (`app/domain/trading_engine/candle_loader.rb`)
- **Entry**: `.call(instrument_ids:, dependencies:)`
- **Dependencies**: `{ [indicator_name, interval] => max_offset }` — extracted from compiled rule plan
- **SQL**: Uses `ROW_NUMBER() OVER (PARTITION BY instrument_id ORDER BY timestamp DESC)` to fetch latest N candles
- **Returns**: `{ instrument_id => { interval => [candle_hashes] } }`
- **Key behavior**: Skips instruments with < max_offset + 1 candles (insufficient data)
- **Lookback calculation**:
  - 5minute: 75 candles/day → `(offset + 10) / 75` days
  - 15minute: 25 candles/day → `(offset + 10) / 25` days
  - day: 1 candle/day → `(offset + 10)` days

### TradingEngine::RedisCandleLoader (`app/domain/trading_engine/redis_candle_loader.rb`)
- Reads candle data from Redis sorted sets (`candles:{interval}:{instrument_id}`) written by `LtpAggregator`
- Used by `Rules::Evaluation` as the **primary** data source — SQL `CandleLoader` fills only the gaps

### ZerodhaImportService (`app/services/instruments/historical_candles/zerodha_import_service.rb`)
- Constructor: `api_service, instrument, interval, from_timestamp, to_timestamp, with_oi`
- Calls Zerodha API → maps `[timestamp, o, h, l, c, v, oi]` → `upsert_all`
- Token lookup: NSE broker first, BSE fallback

## Queue Configuration

- **`candle_sync` queue**: 1 worker only — intentionally single-threaded to respect Zerodha API rate limits (3 requests/second)
- **`market_data` queue**: 5 workers — handles Flush5mJob, WebSocket control jobs, TrimTickStreamJob
- **`default` queue**: 10 workers — handles day/15m aggregation

## Model

**`Instruments::HistoricalCandle`** — see [instruments.md](instruments.md) for full schema.

Key intervals used by this module:
- `5minute` (3) — written by Flush5mJob from Redis
- `15minute` (5) — aggregated from 3x 5minute candles
- `day` (8) — aggregated from all 5minute candles since 9:15 AM

## Specs

| Area | File |
|------|------|
| Flush5mJob | `spec/sidekiq/market_data/timeframe/flush5m_job_spec.rb` |
| BuildDailyJob | `spec/sidekiq/market_data/timeframe/build_daily_job_spec.rb` |
| Build15mJob | `spec/sidekiq/market_data/timeframe/build15m_job_spec.rb` |
| SyncHistoricalCandleJob | `spec/sidekiq/market_data/sync_historical_candle_job_spec.rb` |
| CandleLoader | `spec/domain/trading_engine/candle_loader_spec.rb` |
| ZerodhaImportService | `spec/services/instruments/historical_candles/zerodha_import_service_spec.rb` |

## Key Patterns

- **Bucket-based flush**: Always flushes the _previous_ 5-minute bucket (1.minute.ago), ensuring the candle is complete before persisting
- **Cascading aggregation**: Flush5mJob chains → BuildDailyJob (always) + Build15mJob (always) + SyncHistoricalCandleJob (hourly)
- **Upsert everywhere**: All DB writes use `upsert_all` with unique constraints to be idempotent
- **API rate limiting**: candle_sync queue with single worker + 1-second minimum interval between batches of 3
- **Hourly correction**: SyncHistoricalCandleJob re-fetches from broker API to correct any aggregation drift
