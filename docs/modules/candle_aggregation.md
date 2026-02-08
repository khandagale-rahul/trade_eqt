# Candle Aggregation & Persistence Module

Flushes real-time 5-minute candles from Redis to PostgreSQL, aggregates higher timeframes (15m, day), and syncs historical data from Zerodha API.

## Data Flow

```
Redis Hash (zerodha_candle:5m:{id}:{bucket})
    ↓ CandleFlushJob (every 5 min)
DB: instruments_historical_candles (5minute interval)
    ↓ AggregateDayCandleJob (always)
DB: instruments_historical_candles (day interval)
    ↓ Aggregate15MinuteCandleJob (at 15-min boundaries)
DB: instruments_historical_candles (15minute interval)
    ↓ SyncHistoricalCandleJob (hourly + post-market)
DB: corrected candles from Zerodha API
```

## Background Jobs

### CandleFlushJob (`app/sidekiq/zerodha/candle_flush_job.rb`)
- **Queue**: default | **Lock**: until_executed, 4min timeout
- **Cron**: `*/5 9-15 * * *`
- **Gate**: `TradingDay.open?`
- **Logic**:
  1. Calculates bucket for 5 minutes ago: `(5.minutes.ago.to_i / 300) * 300`
  2. Scans Redis keys: `zerodha_candle:5m:*:{bucket}`
  3. Maps Zerodha tokens → instrument IDs via `Instruments::Broker.zerodha.pluck(:token, :instrument_id).to_h`
  4. Extracts OHLC from each Redis hash (o, h, l, c fields)
  5. Upserts to `Instruments::HistoricalCandle` with `unique_by: [:instrument_id, :interval, :timestamp]`
- **Triggers aggregation jobs**:
  - Always: `AggregateDayCandleJob`
  - At minute % 15 == 0: `Aggregate15MinuteCandleJob`
  - At minute == 0 (hourly): `SyncHistoricalCandleJob` with from_timestamp=9:15 AM

### AggregateDayCandleJob (`app/sidekiq/zerodha/aggregate_day_candle_job.rb`)
- **Queue**: default | **Lock**: until_executed, 4min timeout
- **Called by**: CandleFlushJob on every run
- **Logic**:
  1. Finds instruments with 5minute candles since 9:15 AM today
  2. For each instrument:
     - `find_or_initialize_by(instrument_id:, interval: "day", timestamp: beginning_of_day)`
     - Aggregates: open=first, high=max, low=min, close=last, volume=sum
     - `save!`

### Aggregate15MinuteCandleJob (`app/sidekiq/zerodha/aggregate_15_minute_candle_job.rb`)
- **Queue**: default | **Lock**: until_executed, 5min timeout
- **Trigger**: Only at 15-minute boundaries (minute % 15 == 0)
- **Logic**:
  1. Calculates 15-minute bucket: `bucket_start = Time.current.beginning_of_minute - 15.minutes`
  2. Identifies 3 required 5-minute timestamps: `[bucket_start, +5min, +10min]`
  3. Only processes instruments with all 3 candles present:
     ```ruby
     .group(:instrument_id).having("COUNT(DISTINCT timestamp) = 3")
     ```
  4. Aggregates: open=first, high=max, low=min, close=last, volume=sum
  5. Upserts with unique_by constraint

### SyncHistoricalCandleJob (`app/sidekiq/zerodha/sync_historical_candle_job.rb`)
- **Queue**: `candle_sync` (single worker — rate-limited)
- **Lock**: until_executed, 30min timeout
- **Cron**: `0 16 * * *` (post-market), also triggered hourly by CandleFlushJob
- **Parameters**: optional `from_timestamp`, `to_timestamp` (defaults: 9:15 AM → now)
- **Gate**: `TradingDay.open?`, date range max 30 days
- **Logic**:
  1. Iterates `Instrument.available_for_trading` in batches of 100
  2. Syncs intervals: `["5minute", "15minute", "day"]`
  3. Batches API calls by 3 (`API_RATE_LIMIT`) with 1-second minimum interval
  4. Calls `Instruments::HistoricalCandles::ZerodhaImportService` for each (instrument, interval)

## Services

### CandleLoaderService (`app/services/market_data/candle_loader_service.rb`)
- **Entry**: `.call(instrument_ids:, dependencies:)`
- **Dependencies**: `{ [indicator_name, interval] => max_offset }` — extracted from compiled rule plan
- **SQL**: Uses `ROW_NUMBER() OVER (PARTITION BY instrument_id ORDER BY timestamp DESC)` to fetch latest N candles
- **Returns**: `{ instrument_id => { interval => [candle_hashes] } }`
- **Key behavior**: Skips instruments with < max_offset + 1 candles (insufficient data)
- **Lookback calculation**:
  - 5minute: 75 candles/day → `(offset + 10) / 75` days
  - 15minute: 25 candles/day → `(offset + 10) / 25` days
  - day: 1 candle/day → `(offset + 10)` days

### ZerodhaImportService (`app/services/instruments/historical_candles/zerodha_import_service.rb`)
- Constructor: `api_service, instrument, interval, from_timestamp, to_timestamp, with_oi`
- Calls Zerodha API → maps `[timestamp, o, h, l, c, v, oi]` → `upsert_all`
- Token lookup: NSE broker first, BSE fallback

## Queue Configuration

- **`candle_sync` queue**: 1 worker only — intentionally single-threaded to respect Zerodha API rate limits (3 requests/second)
- **`default` queue**: 10 workers — handles CandleFlushJob, day/15m aggregation

## Model

**`Instruments::HistoricalCandle`** — see [instruments.md](instruments.md) for full schema.

Key intervals used by this module:
- `5minute` (3) — written by CandleFlushJob from Redis
- `15minute` (5) — aggregated from 3x 5minute candles
- `day` (8) — aggregated from all 5minute candles since 9:15 AM

## Specs

| Area | File |
|------|------|
| CandleFlushJob | `spec/sidekiq/zerodha/candle_flush_job_spec.rb` |
| AggregateDayCandleJob | `spec/sidekiq/zerodha/aggregate_day_candle_job_spec.rb` |
| Aggregate15MinuteCandleJob | `spec/sidekiq/zerodha/aggregate_15_minute_candle_job_spec.rb` |
| SyncHistoricalCandleJob | `spec/sidekiq/zerodha/sync_historical_candle_job_spec.rb` |
| CandleLoaderService | `spec/services/market_data/candle_loader_service_spec.rb` |
| ZerodhaImportService | `spec/services/instruments/historical_candles/zerodha_import_service_spec.rb` |

## Key Patterns

- **Bucket-based flush**: Always flushes the _previous_ 5-minute bucket (5.minutes.ago), ensuring the candle is complete before persisting
- **Cascading aggregation**: CandleFlushJob chains → AggregateDayCandleJob (always) + Aggregate15MinuteCandleJob (at boundaries) + SyncHistoricalCandleJob (hourly)
- **Upsert everywhere**: All DB writes use `upsert_all` or `find_or_initialize_by` + `save!` with unique constraints to be idempotent
- **API rate limiting**: candle_sync queue with single worker + 1-second minimum interval between batches of 3
- **Hourly correction**: SyncHistoricalCandleJob re-fetches from Zerodha API to correct any aggregation drift
