# Instruments Module

Financial instrument management — import, store, and maintain instrument data from exchanges and brokers.

## Models

### Instrument (`app/models/instrument.rb`)
- **Enum**: `status` (active: 1, default: active)
- **Columns**: symbol, name, isin (unique), mis_eligible (boolean, default: false), status
- **Associations**:
  - `has_many :instruments_exchanges` (class: `Instruments::Exchange`, dependent: :delete_all)
  - `has_many :instruments_brokers` (class: `Instruments::Broker`, dependent: :delete_all)
  - `has_many :historical_candles` (class: `Instruments::HistoricalCandle`, dependent: :delete_all)
  - `has_many :orders` (dependent: :restrict_with_error)
- **Scopes**:
  - `.mis_eligible` / `.mis_ineligible` — filter by MIS eligibility
  - `.tradeable` — active + mis_eligible
  - `.available_for_trading` — alias for tradeable

### Instruments::Broker (`app/models/instruments/broker.rb`)
- **Enums**: `broker` (zerodha: 1), `exchange` (nse: 1, bse: 2)
- **Columns**: broker (int), exchange (int), token (string, not null), instrument_id
- **Validations**: presence of token, broker, exchange
- **Unique index**: (broker, token)

### Instruments::Exchange (`app/models/instruments/exchange.rb`)
- **Enum**: `exchange` (nse: 1, bse: 2)
- **Columns**: exchange (int), token (string), lot_size (int), tick_size (decimal), instrument_id
- **Unique index**: (instrument_id, exchange)

### Instruments::HistoricalCandle (`app/models/instruments/historical_candle.rb`)
- **Enum**: `interval` — minute: 1, 3minute: 2, 5minute: 3, 10minute: 4, 15minute: 5, 30minute: 6, 60minute: 7, day: 8
- **Columns**: open, high, low, close (decimal 15,6), volume (bigint), open_interest, timestamp, interval, instrument_id
- **Validations**: presence of open, high, low, close, timestamp, volume
- **Scope**: `.todays` — today's candles
- **Unique index**: (instrument_id, interval, timestamp)

### Namespace Module (`app/models/instruments.rb`)
- Defines `table_name_prefix = "instruments_"` for all namespaced models

## Services

### Import Pipeline

| Service | File | Source | Purpose |
|---------|------|--------|---------|
| `Instruments::ImportService` | `app/services/instruments/import_service.rb` | Facade | Delegates to source.import |
| `Instruments::Imports::Exchange::NseService` | `app/services/instruments/imports/exchange/nse_service.rb` | NSE CSV | Creates/updates Instrument via find_or_initialize_by(isin:), filters SERIES=="EQ" |
| `Instruments::Imports::Exchange::BseService` | `app/services/instruments/imports/exchange/bse_service.rb` | BSE CSV | Creates/updates Instrument via find_or_initialize_by(isin:) |
| `Instruments::Imports::Broker::ZerodhaService` | `app/services/instruments/imports/broker/zerodha_service.rb` | Zerodha API | Updates Instruments::Exchange and Instruments::Broker records (tokens, lot_size, tick_size) |
| `Instruments::Imports::DataProvider::UpstoxMisService` | `app/services/instruments/imports/data_provider/upstox_mis_service.rb` | Upstox gzip JSON | Bulk-updates mis_eligible flag for all instruments |

### Historical Candle Import

**`Instruments::HistoricalCandles::ZerodhaImportService`** (`app/services/instruments/historical_candles/zerodha_import_service.rb`)
- Constructor: `api_service, instrument, interval, from_timestamp, to_timestamp, with_oi`
- Calls Zerodha API → maps candle array [timestamp, o, h, l, c, v, oi] → `upsert_all` with unique_by constraint
- Token lookup: tries NSE broker first, falls back to BSE

### Market Data Loading

**`MarketData::CandleLoader`** (`app/services/market_data/candle_loader_service.rb`)
- Entry: `.call(instrument_ids:, dependencies:)`
- Dependencies format: `{ [indicator_name, interval] => max_offset }`
- Uses SQL window function `ROW_NUMBER() OVER (PARTITION BY instrument_id ORDER BY timestamp DESC)` to fetch top N candles
- Returns: `{ instrument_id => { interval => [candle_hashes] } }`
- Skips instruments with insufficient candles (< max_offset + 1)
- Lookback calculation: 5min=75 candles/day, 15min=25/day, day=1/day

## Background Jobs

### MarketData::DailyInstrumentDetailImportJob (`app/sidekiq/daily_instrument_detail_import_job.rb`)
- **Queue**: default | **Lock**: until_executed, 10min timeout
- **Gate**: `TradingDay.open?`
- **Sequence**: NSE → BSE → Zerodha → Upstox MIS eligibility
- **Cron**: Scheduled in `config/schedule.yml` (08:30)

## Controller

### InstrumentsController (`app/controllers/instruments_controller.rb`)
- **Actions**: index only
- Loads available_for_trading instruments with eager-loaded exchanges
- Calculates LTP via `TechnicalIndicators::Ltp`

## Views

- `app/views/instruments/index.html.haml` — instrument listing with LTP
- `app/views/instruments/historical_candles/` — CRUD views for historical candles

## Specs

| Area | File |
|------|------|
| Model | `spec/models/instrument_spec.rb` |
| NSE Import | `spec/services/instruments/imports/exchange/nse_service_spec.rb` |
| BSE Import | `spec/services/instruments/imports/exchange/bse_service_spec.rb` |
| Zerodha Import | `spec/services/instruments/imports/broker/zerodha_service_spec.rb` |
| Upstox MIS | `spec/services/instruments/imports/data_provider/upstox_mis_service_spec.rb` |
| Import Facade | `spec/services/instruments/import_service_spec.rb` |
| Candle Import | `spec/services/instruments/historical_candles/zerodha_import_service_spec.rb` |
| Candle Loader | `spec/services/market_data/candle_loader_service_spec.rb` |
| Daily Import Job | `spec/sidekiq/daily_instrument_detail_import_job_spec.rb` |

## Key Patterns

- **Upsert pattern**: All import services use `find_or_initialize_by` or `upsert_all` with unique constraints to be idempotent
- **MIS eligibility**: Global reset → selective enable (prevents stale eligibility)
- **Token resolution**: NSE preferred over BSE when looking up broker tokens
- **Candle loader lookback**: Overestimates days needed (adds +10 buffer) to avoid insufficient data at day boundaries
