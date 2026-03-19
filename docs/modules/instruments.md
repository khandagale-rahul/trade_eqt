# Instruments Module

Financial instrument management — import, store, and maintain instrument data from exchanges and brokers.

## Models

### Instrument (`app/models/instrument.rb`)
- **Enums**: `status` (active: 1, default: active), `exchange` (nse: 1, bse: 2) — no AR-level default
- **Columns**: symbol, name, isin, exchange (int, not null, default 1), exchange_token (string), zerodha_token (string), lot_size (int), tick_size (decimal 10,2), mis_eligible (boolean, default: false), status
- **Unique index**: `(isin, exchange)` — one record per instrument per exchange
- **Index**: `zerodha_token`
- **Associations**:
  - `has_many :historical_candles` (class: `Instruments::HistoricalCandle`, dependent: :delete_all)
  - `has_many :orders` (dependent: :restrict_with_error)
- **Scopes**:
  - `.mis_eligible` / `.mis_ineligible` — filter by MIS eligibility
  - `.tradeable` — active + mis_eligible
  - `.available_for_trading` — alias for tradeable

### Instruments::HistoricalCandle (`app/models/instruments/historical_candle.rb`)
- **Enum**: `interval` — minute: 1, 3minute: 2, 5minute: 3, 10minute: 4, 15minute: 5, 30minute: 6, 60minute: 7, day: 8
- **Columns**: open, high, low, close (decimal 15,6), volume (bigint), open_interest, timestamp, interval, instrument_id
- **Validations**: presence of open, high, low, close, timestamp, volume
- **Scope**: `.todays` — today's candles
- **Unique index**: (instrument_id, interval, timestamp)

### Namespace Module (`app/models/instruments.rb`)
- Defines `table_name_prefix = "instruments_"` for all namespaced models

## Schema Notes

The schema uses **one instrument record per exchange** (flattened from the previous 3-table design).
Broker/exchange data (tokens, lot_size, tick_size) lives directly on `instruments`.
BSE import is disabled — NSE-only for now.

## Services

### Import Pipeline

| Service | File | Source | Purpose |
|---------|------|--------|---------|
| `Instruments::ImportService` | `app/services/instruments/import_service.rb` | Facade | Delegates to source.import |
| `Instruments::Imports::Exchange::NseService` | `app/services/instruments/imports/exchange/nse_service.rb` | NSE CSV | Creates/updates Instrument via find_or_initialize_by(isin:, exchange: :nse), filters SERIES=="EQ" |
| `Instruments::Imports::Exchange::BseService` | `app/services/instruments/imports/exchange/bse_service.rb` | — | **Disabled** — import body is a no-op |
| `Instruments::Imports::Broker::ZerodhaService` | `app/services/instruments/imports/broker/zerodha_service.rb` | Zerodha API | Pre-loads all NSE instruments into memory via `index_by(&:symbol)`, then iterates Zerodha CSV updating zerodha_token, exchange_token, lot_size, tick_size directly on Instrument (NSE rows only). Handles NSE segment suffixes (e.g. `-BE`) — tries exact symbol match first, then strips known suffix (`NSE_SEGMENT_SUFFIXES`) as fallback |
| `Instruments::Imports::DataProvider::UpstoxMisService` | `app/services/instruments/imports/data_provider/upstox_mis_service.rb` | Upstox gzip JSON | Bulk-updates mis_eligible flag for all instruments |

### Historical Candle Import

**`Instruments::HistoricalCandles::ZerodhaImportService`** (`app/services/instruments/historical_candles/zerodha_import_service.rb`)
- Constructor: `api_service, instrument, interval, from_timestamp, to_timestamp, with_oi`
- Calls Zerodha API → maps candle array [timestamp, o, h, l, c, v, oi] → `upsert_all` with unique_by constraint
- Token lookup: uses `instrument.zerodha_token` directly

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
- **Sequence**: NSE → Zerodha → Upstox MIS eligibility (BSE sync disabled)
- **Cron**: Scheduled in `config/schedule.yml` (08:30)

## Controller

### InstrumentsController (`app/controllers/instruments_controller.rb`)
- **Actions**: index only
- Loads available_for_trading instruments
- Calculates LTP via `TechnicalIndicators::Ltp`

## Views

- `app/views/instruments/index.html.haml` — instrument listing with LTP and exchange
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
- **Token resolution**: `instrument.zerodha_token` used directly (no join to broker table)
- **Candle loader lookback**: Overestimates days needed (adds +10 buffer) to avoid insufficient data at day boundaries
- **ZerodhaService pre-load**: Pre-loads all NSE instruments into a `symbol → instrument` hash before CSV iteration to avoid N+1 queries during token sync
- **NSE segment suffix handling**: Zerodha may append NSE settlement-segment suffixes to trading symbols (e.g. `SYMBOL-BE` when a stock moves into Trade-to-Trade / Book Entry). `ZerodhaService` tries an exact symbol match first; if not found, strips any suffix matching `NSE_SEGMENT_SUFFIXES` (`-BE`, `-BL`, `-N`, `-W`, `-SM`, `-ST`) and retries. This ensures tokens stay up-to-date even when NSE reclassifies an instrument's segment.
