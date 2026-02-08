# Real-Time Data Pipeline Module

WebSocket connections to Zerodha for live market ticks, Redis Stream-based ingestion, and tick aggregation into candles.

## Architecture Overview

```
Zerodha WebSocket API (wss://ws.kite.trade)
    ↓ binary tick packets
zerodha_ws_1 / zerodha_ws_2 (Supervisor processes)
    ↓ ConnectionManager → TickHandler → Parser → StreamProducer
Redis Stream (stream:ticks, XADD pipelined)
    ↓ XREADGROUP (candle_group consumer)
tick_stream_consumer process
    ↓ Aggregator (Lua script, atomic OHLC update)
Redis Hash (zerodha_candle:5m:{id}:{bucket}) + Redis Key (zerodha:ltp:{id})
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
- Entry point: calls `Zerodha::Websocket::Tick::StreamConsumer.start`
- Runs as infinite loop consuming from Redis Stream

## Services

### Connection Management

**`Zerodha::Websocket::ConnectionManager`** (`app/services/zerodha/websocket/connection_manager.rb`)
- Valid batches: 1, 2 (enforced via `VALID_BATCHES`)
- Loads all Zerodha broker tokens for tradeable instruments
- Splits tokens: batch 1 = `tokens[0...mid]`, batch 2 = `tokens[mid..]`
- Creates `EstablishConnection` with api_key + access_token from `ApiConfiguration.for_admin.active.zerodha.last`
- Subscribes to tokens in "quote" mode
- `keep_running` loop: checks `zerodha:ws{batch}:command == "stop"` every 3 seconds
- On connect: sets `zerodha:ws{batch}:running` = "1"
- On disconnect: sets running = "0"
- On message: updates `zerodha:ws{batch}:heartbeat` with current timestamp

**`Zerodha::Websocket::EstablishConnection`** (`app/services/zerodha/websocket/establish_connection.rb`)
- Uses `websocket-client-simple` gem
- WebSocket URL: `wss://ws.kite.trade?api_key=...&access_token=...`
- Subscribe message format: `{"a":"mode","v":[mode,[tokens]]}`
- Callbacks: on_connect, on_message, on_error, on_disconnect

### Tick Processing

**`Zerodha::Websocket::TickHandler`** (`app/services/zerodha/websocket/tick_handler.rb`)
- Calls `Parser.call(binary_data)` → `StreamProducer.publish_batch(ticks, time)`

**`Zerodha::Websocket::Tick::Parser`** (`app/services/zerodha/websocket/tick/parser.rb`)
- Parses Zerodha binary tick format:
  - First 2 bytes: packet count (big-endian short)
  - Per packet: 2-byte length + payload
- Payload sizes:
  - **8 bytes** (LTP): instrument_token, last_price
  - **28/32 bytes** (Quote - indices): + OHLC, change, timestamp
  - **44 bytes** (Quote - equity): + last_quantity, average_price, volume, buy/sell qty, day OHLC
  - **184 bytes** (Full): + OI, market depth (5 levels bid/ask)

**`Zerodha::Websocket::Tick::StreamProducer`** (`app/services/zerodha/websocket/tick/stream_producer.rb`)
- Writes to Redis Stream `stream:ticks` via pipelined `XADD`
- Fields per entry: `instrument_token`, `last_price`, `mode`, `ts`

**`Zerodha::Websocket::Tick::StreamConsumer`** (`app/services/zerodha/websocket/tick/stream_consumer.rb`)
- **Includes**: `ServiceLoggable`
- Consumer group: `candle_group`, consumer: `agg_{hostname}`
- Reads: `XREADGROUP(GROUP, CONSUMER, "stream:ticks", ">", count: 1000, block: 2000)`
- Loads instrument token → ID mapping from `Instruments::Broker.zerodha`
- Processes each message → `Aggregator.process(data, instrument_id)` → `XACK`
- Logs stats every 60 seconds

**`Zerodha::Websocket::Tick::Aggregator`** (`app/services/zerodha/websocket/tick/aggregator.rb`)
- Aggregates ticks into 5-minute candle buckets in Redis
- Bucket calculation: `(ts.to_i / 300) * 300`
- **Lua script** (`LUA_CANDLE_UPDATE`): atomic OHLC update
  - New candle: sets o=h=l=c=price
  - Existing candle: h=max(h, price), l=min(l, price), c=price
  - Auto-expire: 900 seconds (15 minutes)
- Also caches LTP: `zerodha:ltp:{instrument_id}` with 15-min TTL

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
| `zerodha_candle:5m:{instrument_id}:{bucket}` | Hash | 900s | 5-min OHLC (o, h, l, c, u fields) |
| `zerodha:ltp:{instrument_id}` | String | 900s | Last traded price cache |

**Note**: Keys with `ws{N}` use Redis DB 1 (`REDIS_WS_URL`). All other keys use Redis DB 0 (`REDIS_URL`).

## Config & Initialization

- **Redis connection pool**: `config/initializers/redis_connection_pool.rb` — `TradeEqt.redis` (thread-safe via ConnectionPool::Wrapper)
- **Stream consumer group**: `config/initializers/redis_streams.rb` — creates `candle_group` on `stream:ticks` (idempotent, catches BUSYGROUP)
- **Trim job**: `TrimTickStreamJob` — cron maintenance job to trim old stream entries

## Concerns

**`ServiceLoggable`** (`app/models/concerns/service_loggable.rb`)
- Used by: `bin/zerodha_ws`, `bin/tick_stream_consumer`
- Log path: `log/services/{service_name}.log`
- Format: `[timestamp] [ServiceName] [SEVERITY] [PID:xxx] message | key=value`
- Helpers: `log_service_start`, `log_service_stop`, `log_service_error`, `log_info`, `log_warn`, `log_error`

## Specs

| Area | File |
|------|------|
| ConnectionManager | `spec/services/zerodha/websocket/connection_manager_spec.rb` |
| Tick Parser | `spec/services/zerodha/websocket/tick/parser_spec.rb` |
| Tick Aggregator | `spec/services/zerodha/websocket/tick/aggregator_spec.rb` |
| StreamConsumer | `spec/services/zerodha/websocket/tick/stream_consumer_spec.rb` |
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
