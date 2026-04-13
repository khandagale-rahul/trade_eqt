# Real-Time Data Pipeline Module

WebSocket connections to Zerodha for live market ticks, Redis Stream-based ingestion, and tick aggregation into candles.

## Architecture Overview

```
Zerodha WebSocket API (wss://ws.kite.trade)
    ↓ binary tick packets
zerodha_ws_1 / zerodha_ws_2 (Supervisor processes)
    ↓ ConnectionManager → Tick::Manager → Parser → StreamProducer
Redis Stream (stream:ticks, XADD pipelined)
    ↓ XREADGROUP (candle_group consumer)
tick_stream_consumer process
    ↓ LtpAggregator (Lua scripts, atomic OHLC update)
Redis Hash (candle:5m:{id}:{bucket}, DB 2) — used by Flush5mJob
Redis Sorted Set (candles:{interval}:{id}, DB 0) — used by RedisCandleLoader
Redis Key (ltp:{id}, DB 0) — used by order jobs and trailing SL
```

## Bin Scripts

### `bin/zerodha_ws`
- **Class**: `ZerodhaWebsocketSupervisor`
- **Includes**: `ServiceLoggable`
- **CLI**: `--batch=<1|2>` — which instrument batch to handle
- **Redis**: Connects to `REDIS_WS_URL` (default: `redis://localhost:6379/1`)
- **Loop**: Polls `zerodha:ws{batch}:command` every 1 second
  - `"start"` → spawns `ConnectionManager.call(batch:)` in new thread
  - `"restart"` → stops connection, 5s cooldown, then sets command to "start"
  - `"stop"` → waits for connection to stop, deletes command key

### `bin/tick_stream_consumer`
- Entry point: calls `MarketData::Core::StreamConsumer.start`
- Runs as infinite loop consuming from Redis Stream

## Services

### Connection Management

**`MarketData::Brokers::Zerodha::Websocket::ConnectionManager`** (`app/domain/market_data/brokers/zerodha/websocket/connection_manager.rb`)
- Valid batches: 1, 2 (enforced via `VALID_BATCHES`)
- Loads all Zerodha broker tokens for tradeable instruments
- Splits tokens: batch 1 = `tokens[0...mid]`, batch 2 = `tokens[mid..]`
- Creates `EstablishConnection` with api_key + access_token from `ApiConfiguration.for_admin.active.zerodha.last`
- Subscribes to tokens in "quote" mode
- `keep_running` loop: checks `zerodha:ws{batch}:command == "stop"` every 3 seconds
- On connect: sets `zerodha:ws{batch}:running` = "1"
- On disconnect: sets running = "0"
- On message: calls `Tick::Manager.call(binary_data, time)` and updates `zerodha:ws{batch}:heartbeat`

**`MarketData::Brokers::Zerodha::Websocket::EstablishConnection`** (`app/domain/market_data/brokers/zerodha/websocket/establish_connection.rb`)
- Uses `websocket-client-simple` gem
- WebSocket URL: `wss://ws.kite.trade?api_key=...&access_token=...`
- Subscribe message format: `{"a":"mode","v":[mode,[tokens]]}`
- Callbacks: on_connect, on_message, on_error, on_disconnect

### Tick Processing

**`MarketData::Brokers::Zerodha::Tick::Manager`** (`app/domain/market_data/brokers/zerodha/tick/manager.rb`)
- Entry point called by `ConnectionManager` on each WebSocket message
- Calls `Parser.call(binary_data)` → normalizes ticks (adds `broker:`, strips raw fields) → `StreamProducer.publish_batch(normalized_ticks)`

**`MarketData::Brokers::Zerodha::Tick::Parser`** (`app/domain/market_data/brokers/zerodha/tick/parser.rb`)
- Parses Zerodha binary tick format:
  - First 2 bytes: packet count (big-endian short)
  - Per packet: 2-byte length + payload
- Payload sizes:
  - **8 bytes** (LTP): instrument_token, last_price
  - **28/32 bytes** (Quote - indices): + OHLC, change, timestamp
  - **44 bytes** (Quote - equity): + last_quantity, average_price, volume, buy/sell qty, day OHLC
  - **184 bytes** (Full): + OI, market depth (5 levels bid/ask)

**`MarketData::Core::StreamProducer`** (`app/domain/market_data/core/stream_producer.rb`)
- Writes to Redis Stream `stream:ticks` via pipelined `XADD`
- Fields per entry: `broker`, `instrument_token`, `last_price`, `mode`, `ts`

**`MarketData::Core::StreamConsumer`** (`app/domain/market_data/core/stream_consumer.rb`)
- **Includes**: `ServiceLoggable`
- Consumer group: `candle_group`, consumer: `agg_{hostname}`
- Reads: `XREADGROUP(GROUP, CONSUMER, "stream:ticks", ">", count: 1000, block: 2000)`
- Loads instrument token → ID mapping from `Instrument.where.not(zerodha_token: nil)` (refreshed every 1 hour)
- On startup: recovers any pending (unACKed) entries from a previous crash, then enqueues `MarketData::SeedCandleCacheJob`
- Processes each batch → `LtpAggregator.process_batch(ticks)` → `XACK`
- Logs processing stats every 60 seconds (only during active trading sessions)

**`MarketData::Core::LtpAggregator`** (`app/domain/market_data/core/ltp_aggregator.rb`)
- Processes a batch of `[data, instrument_id]` pairs in two pipelined Redis calls:
  - **DB 0** (`TradeEqt.redis`): `setex("ltp:{id}", 1.hour, price)` + `LUA_UPSERT_CANDLE` on sorted sets `candles:5minute:{id}`, `candles:15minute:{id}`, `candles:day:{id}` (capped at 100 candles each)
  - **DB 2** (`TradeEqt.redis_stream`): `LUA_CANDLE_UPDATE` on hash `candle:5m:{id}:{bucket}` (900s TTL, used by Flush5mJob)
- **Recovery mode** (`recovery: true`): skips DB 0 writes to avoid overwriting live data with stale pending ticks
- **`LUA_CANDLE_UPDATE`** (hash, DB 2): atomic OHLC update — new candle sets o=h=l=c=price; existing updates h=max, l=min, c=price; expires in 900s
- **`LUA_UPSERT_CANDLE`** (sorted set, DB 0): same OHLC logic, stores candles as JSON members scored by bucket timestamp; trims to `MAX_CANDLES = 100`

## Background Jobs

### WebSocket Lifecycle Jobs (`app/sidekiq/zerodha/websocket/`)

| Job | Cron | Purpose |
|-----|------|---------|
| `StartJob` | `14 9 * * *` | Sets ws1/ws2 command to "start" (gates on TradingDay.open?) |
| `StopJob` | `30 15 * * *` | Sets ws1/ws2 command to "stop" |
| `HealthCheckJob` | `*/1 9-15 * * *` | Checks heartbeat age; if >10s, triggers RestartJob |
| `RestartJob` | On-demand | Sets ws{batch} command to "restart" |

All jobs: queue=default, lock=until_executed

## Redis Key Patterns

| Key | Type | TTL | Purpose |
|-----|------|-----|---------|
| `zerodha:ws{N}:command` | String | none | Control: start/stop/restart |
| `zerodha:ws{N}:running` | String | none | Status: "0" or "1" |
| `zerodha:ws{N}:heartbeat` | String | none | Last heartbeat unix timestamp |
| `zerodha:ws{N}:command:description` | String | none | Optional restart reason |
| `stream:ticks` | Stream | persistent | Incoming tick data |
| `candle:5m:{instrument_id}:{bucket}` | Hash | 900s | 5-min OHLC (o, h, l, c, u fields) — DB 2 — used by Flush5mJob |
| `candles:5minute:{instrument_id}` | Sorted Set | no TTL | 5-min candles as JSON, scored by bucket timestamp — DB 0 — used by RedisCandleLoader |
| `candles:15minute:{instrument_id}` | Sorted Set | no TTL | 15-min candles as JSON, scored by bucket timestamp — DB 0 |
| `candles:day:{instrument_id}` | Sorted Set | no TTL | Day candles as JSON, scored by day start timestamp — DB 0 |
| `ltp:{instrument_id}` | String | 1h | Last traded price cache — DB 0 |

**Note**: Keys with `ws{N}` use Redis DB 3 (`REDIS_WS_URL`). Stream/candle hash keys use DB 2 (`REDIS_STREAM_URL`). All other keys (LTP, sorted sets) use DB 0 (`REDIS_URL`).

## Config & Initialization

- **Redis connection pool**: `config/initializers/redis_connection_pool.rb` — `TradeEqt.redis` (thread-safe via ConnectionPool::Wrapper)
- **Stream consumer group**: `config/initializers/redis_streams.rb` — creates `candle_group` on `stream:ticks` (idempotent, catches BUSYGROUP)
- **Trim job**: `MarketData::Maintenance::TrimTickStreamJob` — cron maintenance job to trim old stream entries

## Concerns

**`ServiceLoggable`** (`app/models/concerns/service_loggable.rb`)
- Used by: `bin/zerodha_ws`, `bin/tick_stream_consumer`
- Log path: `log/services/{service_name}.log`
- Format: `[timestamp] [ServiceName] [SEVERITY] [PID:xxx] message | key=value`
- Helpers: `log_service_start`, `log_service_stop`, `log_service_error`, `log_info`, `log_warn`, `log_error`

## Specs

| Area | File |
|------|------|
| ConnectionManager | `spec/domain/market_data/brokers/zerodha/websocket/connection_manager_spec.rb` |
| EstablishConnection | `spec/domain/market_data/brokers/zerodha/websocket/establish_connection_spec.rb` |
| Tick Manager | `spec/domain/market_data/brokers/zerodha/tick/manager_spec.rb` |
| Tick Parser | `spec/domain/market_data/brokers/zerodha/tick/parser_spec.rb` |
| LtpAggregator | `spec/domain/market_data/core/ltp_aggregator_spec.rb` |
| StreamConsumer | `spec/domain/market_data/core/stream_consumer_spec.rb` |
| StreamProducer | `spec/domain/market_data/core/stream_producer_spec.rb` |
| StartJob | `spec/sidekiq/zerodha/websocket/start_job_spec.rb` |
| StopJob | `spec/sidekiq/zerodha/websocket/stop_job_spec.rb` |
| HealthCheckJob | `spec/sidekiq/zerodha/websocket/health_check_job_spec.rb` |
| RestartJob | `spec/sidekiq/zerodha/websocket/restart_job_spec.rb` |

## Key Patterns

- **Multi-batch parallelism**: Two supervisor processes split the instrument set for parallel WebSocket connections
- **Redis Stream consumer group**: Enables reliable, at-least-once delivery with `XREADGROUP` + `XACK`
- **Lua atomic aggregation**: Single Redis round-trip for OHLC update, no race conditions between ticks
- **Heartbeat health check**: 10-second staleness threshold triggers automatic restart
- **Graceful shutdown**: Supervisor waits for connection to fully stop before acknowledging, 5-second cooldown between cycles
