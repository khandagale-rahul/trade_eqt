# TradeEqt v2 — Build Phases (Go trade-engine)

> Companion document: [`v2-rails-go-split.md`](./v2-rails-go-split.md) — the target architecture these phases build toward.

## How to use this document

Each phase below is a **self-contained build brief** you can paste into a Claude Code session to implement
that slice end-to-end. Build the phases in order — each one ends at a verifiable **exit gate** and leaves
the system runnable. A brief always has the same shape:

- **Goal** — what this phase delivers.
- **What exists today** — the Rails code that already does this, to study and port (with file paths).
- **Build (Go) / Build (Rails)** — concrete work: packages, files, schema, endpoints.
- **Wiring** — how it connects to Postgres / Redis / the other service.
- **Exit gate** — how to prove the phase is done.
- **Go concepts** — what you practice in this phase (the learning payoff).

**Standing context for every phase** (so a fresh session has it): one Postgres with a `rails` schema (Rails
writes) and a `trade` schema (Go writes); one Redis with logical DBs; Go publishes events to the
`evt:trade` Redis Stream and Rails reads them; Rails sends commands to Go over localhost REST with an
`X-Service-Token` header; Rails reads Go data through read-only `trade.*` views. Prices/quantities use
`shopspring/decimal`, never `float64`. Times are stored UTC, rendered IST, with market-hours gating in one
module.

---

## Phase 1 — Foundations & the three channels

**Goal.** Scaffold the `trade-engine` Go service and prove the command / event / read backbone end-to-end
with one trivial example, so every later phase plugs into a working skeleton.

**What exists today.** Rails already runs Redis Streams for ticks — `config/initializers/redis_streams.rb`
(stream `stream:ticks`, group `candle_group`), with `MarketData::Core::StreamProducer` /
`StreamConsumer` showing the `XADD` / consumer-group / `XACK` pattern to mirror. Sidekiq is the existing job
system; asynq is its Go analogue.

**Build (Go).**
- `cmd/{api,ws,consumer,worker,scheduler}/main.go` — thin mains that wire config + start one role each.
- `internal/platform/` — pgx pool + sqlc setup, go-redis client, asynq client/server, koanf/viper config,
  `slog` logger (match the `[ts][svc][sev]` format), Sentry init, and an auth middleware that checks the
  `X-Service-Token` header.
- `internal/api/` — chi server with `/healthz`, `/readyz`, and one demo command `POST /api/v1/ping`
  (returns `{ "ok": true }`, requires the service token).
- `internal/events/` — a Redis-Streams publisher (`XADD evt:trade` with fields `type`, `event_id`, `data`)
  and a demo `PublishPing`.
- goose migration creating the `trade` schema, one demo table (`trade.pings`), one read view
  (`trade.v_pings`), and the `trade_ro` role with `GRANT SELECT` on the view.

**Build (Rails).**
- `config/database.yml` — a `trade` connection on the same server with `schema_search_path: trade`, as a
  read-only connection.
- `app/models/trade_engine_record.rb` — `abstract_class`, read-only; plus a demo `TradeEngine::Ping` mapped
  to `trade.v_pings`.
- A Faraday command client (`X-Service-Token`, timeouts, retry/backoff) pointed at `127.0.0.1`.
- A `evt:trade` consumer process (group `rails_events`) that dedupes on `event_id` and logs each event once.

**Wiring.** `docker-compose.yml` with one Postgres + one Redis; a `Procfile`/overmind config that boots
Rails (web, the `evt:trade` consumer) and the Go roles.

**Exit gate.**
- `cmd/api` boots; `/readyz` passes.
- `POST /api/v1/ping` returns ok with the token and 401 without it.
- Go publishes a ping event → the Rails consumer logs it exactly once; replaying the same `event_id` is
  ignored (dedupe proven).
- Rails reads a seeded `trade.v_pings` row through `TradeEngine::Ping`.

**Go concepts.** Project/package layout, `cmd` vs `internal`, pgx + sqlc, goose migrations, config loading,
`slog`, chi handlers + middleware, go-redis Streams producer/consumer, asynq setup.

---

## Phase 2 — Market data (instruments, ingest, candles)

**Goal.** Stand up the part Go is built for: own the instrument master, ingest Zerodha ticks over WebSocket,
aggregate them into 5m/15m/day candles in Redis + Postgres, and serve live prices to the browser.

**What exists today.**
- Instrument import: `app/services/instruments/import_service.rb`,
  `imports/broker/zerodha_service.rb`, `historical_candles/zerodha_import_service.rb`. Schema is flat —
  `instruments` has `zerodha_token`, `exchange_token`, `lot_size`, `tick_size`, `exchange`.
- WebSocket: `app/domain/market_data/brokers/zerodha/websocket/{connection_manager,establish_connection}.rb`
  and `tick/{tick_manager,parser,aggregator}.rb` (binary tick parsing, batched subscriptions,
  Redis-coordinated supervisors via `zerodha:ws{N}:*` keys).
- Aggregation/flush: `app/domain/market_data/core/{stream_consumer,ltp_aggregator}.rb` and the Sidekiq jobs
  `app/sidekiq/market_data/timeframe/{flush5m_job,build_daily_job,build15m_job}.rb`,
  plus `sync_historical_candle_job.rb`. The Redis bucket math is `floor(ts/300)*300` etc.
- Candle reads: `app/domain/trading_engine/candle_loader.rb` (SQL) and `redis_candle_loader.rb` (Redis
  sorted sets `candles:{interval}:{instrument_id}`).

**Build (Go).**
- `internal/marketdata/` — Zerodha WS client (coder/websocket), batched subscriptions, Redis-WS coordination
  keys, binary tick parser, normalize → `XADD stream:ticks` via a stream producer.
- `consumer` role — read `stream:ticks` (group `candle_group`), update in-progress candle hashes + sorted
  sets in Redis (port the Lua scripts), write `ltp:{instrument_id}`.
- `internal/candles/` — `scheduler` flushes closed 5m candles to `trade.instruments_historical_candles`,
  then builds 15m and day; a historical-sync job (single-threaded for the Zerodha rate limit, like the
  Rails `candle_sync` queue); a `Loader` that reads Redis-first, Postgres-fallback, with the
  `(max_offset + 1)` minimum-candle rule.
- Instrument import job from the Zerodha instrument dump, triggered by a Rails admin command.
- `api` role serves browser **live prices** over WS/SSE, authorized by a short-lived token minted by Rails.
- Read views `trade.v_instruments`, `trade.v_candles_recent`.

**Build (Rails).** Map read-only models to `trade.v_instruments` / `trade.v_candles_recent`; point the chart
UI at them for history and at the Go live-price WS for LTP; an admin button that calls the import command.

**Wiring.** Ticks flow WS → `stream:ticks` → consumer → Redis candles + `ltp:*` → scheduler flush →
Postgres. The live-price path stays within Go + Redis.

**Exit gate.** Against the Zerodha sandbox/replay, ticks land in `stream:ticks`; a **recorded-tick replay**
through `consumer` reproduces golden 5m/15m/day candles + `ltp:*`; a Rails chart renders candles from the
`trade` views and live LTP from the Go WS; the WS supervisor survives a disconnect/reconnect.

**Go concepts.** Goroutines + channels for the supervisor, `context` cancellation, binary parsing, Redis Lua
from Go, the consumer-group + `XACK` + pending-recovery pattern, rate-limited workers.

---

## Phase 3 — Rule engine + cross-language conformance

**Goal.** Port the DSL engine to Go and prove it matches the Ruby engine exactly, so all downstream rule
logic can be trusted.

**What exists today.** `app/domain/trading_engine/rules/{parser,validator,compiler,executor,evaluation}.rb`
(the parser uses Ruby's `Ripper`), the indicator classes in
`app/domain/trading_engine/technical_indicators/` (`Close, Open, High, Low, Ltp, CurrentTime, ParseTime`,
auto-discovered by `Registry`), and the DSL spec in `CLAUDE.md` — intervals `day`/`5minute`/`15minute`;
operators `< > <= >= == != && || + - * / %`; `if/elsif/else` (one expression per branch); top-level variable
assignments; functions like `close('day', 1)`, `ltp()`, `current_time() > parse_time(9, 30)`.

**Build (Go).**
- `internal/rules/` — lexer → **Pratt parser** → AST → validator → compiler → tree-walking evaluator.
- An `Indicator` interface + registry auto-registered at init, one type per built-in indicator.
- Support if/elsif/else, top-level assignments, the operator set, and the interval/offset semantics; reuse
  the Phase-2 `candles.Loader` for data, honoring the `(max_offset + 1)` minimum.
- A **shared JSON conformance corpus** `testdata/conformance/*.json` of `{rule, candles, context, expected}`
  fixtures; a Go test that runs them; a Ruby runner that feeds the same fixtures through
  `TradingEngine::Rules::Executor` (kept as the oracle). Both run in CI.

**Build (Rails).** Wire screener/strategy save to call Go `POST /api/v1/rules/validate`; surface DSL errors
inline. The Ruby engine stays in place (it remains the conformance oracle and powers backtests until
Phase 6).

**Exit gate.** Go and Ruby agree on **100%** of conformance fixtures in CI; invalid rules show inline errors
on save in Rails.

**Go concepts.** Writing a lexer + Pratt parser + AST + evaluator, interfaces + registry pattern, custom
error types, table-driven and golden-file tests.

---

## Phase 4 — Strategy execution

**Goal.** Deploy strategies from Rails into Go, scan entry/exit rules on schedule during market hours, and
surface signals back to Rails.

**What exists today.** `app/sidekiq/strategies/{schedule_execution,scan_entry_rule,scan_exit_rule}_job.rb`;
the `Strategy` AASM model (states `draft → simulation/live → inactive`, `active_mode?`); `Strategies::Execution`
and `RuleExecutions::Instrument`; the `TradingDay.open?` gate that controls whether scans enqueue. Strategies
are either screener-based (run a screener at a time, then entry rules) or custom (a pre-execution rule picks
instruments).

**Build (Go).**
- `trade.strategies_active` table — the executable copy of a deployed strategy config.
- Command handlers `POST /api/v1/strategies/{uuid}/deploy` and `/undeploy`: Go writes/removes the
  `strategies_active` row from the request body and keeps a hot copy in Redis.
- `internal/strategy/` — `scheduler` creates daily executions for active strategies (market-hours +
  trading-day gated), `worker` runs entry scans (and exit scans for open positions) by calling the Phase-3
  evaluator across the strategy's instruments; persist `strategy_executions` / `rule_executions`.
- Publish `evt:trade` `rule.entry_signal` / `rule.exit_signal` events; read views
  `trade.v_strategy_executions`, `trade.v_rule_executions`.

**Build (Rails).** On "go live"/"go simulation", call the deploy command; on deactivate, call undeploy.
Dashboards read the new views directly. The `evt:trade` consumer can already display signals.

**Exit gate.** Deploy a strategy in Rails → Go creates the daily execution and scans on schedule → entry/exit
signals land on `evt:trade` and appear on the Rails dashboard read from the `trade` views.

**Go concepts.** asynq periodic/cron tasks, market-hours/trading-day gating in one module, orchestrating the
evaluator over many instruments, transactional persistence with pgx, event publishing from a worker.

---

## Phase 5 — Order lifecycle (simulation first)

**Goal.** Run the full order lifecycle in Go against a broker adapter, in **simulation mode**, with
idempotency and broker reconciliation, emitting order/SL events.

**What exists today.** `app/sidekiq/orders/*` —
`entry_execution`, `exit_execution`, `create_stop_loss`, `adjust_exit_quantity`, `trailing_stop_loss`,
`sync_from_broker`, `process_postback`, `sync_trades`, `cancel_parent_entry`, `cancel_orphaned_sl`, and
`simulation/check_sl_triggers`. Service objects `Orders::{Place,Cancel,Modify}Service`,
`SyncTradesService`, `PostbackHandler`, `StatusMapper`, `ZerodhaAdapter`. Order enums (from project memory):
`order_type` market/limit/sl/sl_m, `product_type` intraday only, `validity` day/ioc; idempotency via a
unique index on `(strategies_execution_id, instrument_id, transaction_type)` (extend with `stop_loss`);
trailing HWM in Redis `trailing_sl:hwm:{order_id}` (8h TTL). Postbacks are checksum-verified.

**Build (Go).**
- `internal/broker/` — a `Broker` interface (place/modify/cancel/quote/historical/trades) with a Zerodha
  adapter and a **simulation** adapter that fills locally; a checksum-verified postback endpoint
  `POST /broker/postback/{user_public_uid}` that enqueues a process task.
- `internal/orders/` — the lifecycle state machine on asynq tasks:
  `entry.execute → fill → sl.create → sl.adjust → sl.trail(cron) → exit.execute → cancel_parent /
  cancel_orphaned_sl`. Quantity and SL/trailing math in `decimal`; HWM in Redis; market-hours-gated cron for
  trailing SL, broker sync, and simulation SL-trigger checks.
- Idempotency: client order tag (= order id), the unique constraint, and asynq unique locks.
- Every state transition publishes an `evt:trade` `order.*` / `sl.*` event; read views `trade.v_orders`,
  `trade.v_trades`.

**Build (Rails).** The `evt:trade` consumer dispatches `Notifications::DispatchService` on fills; dashboards
read `trade.v_orders` / `trade.v_trades`.

**Exit gate.** A sandbox **simulation** run completes entry→fill→SL→trail→exit; replaying postbacks and
re-running tasks creates **no duplicate orders**; order/SL events land on `evt:trade`; the order appears on
the Rails dashboard.

**Go concepts.** Modeling a state machine on asynq, `decimal` arithmetic, unique-constraint + unique-lock
idempotency, the port/adapter pattern for a swappable broker, checksum verification, cron gating.

---

## Phase 6 — Cut over, then live & backtests

**Goal.** Validate the Go stack against the existing monolith, switch simulation traffic over, then enable
live trading behind a flag and move backtests into Go.

**What exists today.** `app/services/backtest/runner_service.rb` (drives `TradingEngine::Rules::Executor`
bar-by-bar) and `app/domain/trading_engine/backtest_candle_loader.rb` (bulk preload with synthetic
partial-day candles, no future leakage); `Notifications::DispatchService`.

**Build / do.**
- **Cut over.** Run Go alongside the monolith locally on recorded data; diff candles, signals, and
  simulated orders. When they match, switch simulation traffic to v2 and keep the monolith as a local
  fallback until confident.
- **Control-plane settle.** Rails is now auth + authoring CRUD + dashboards + notifications + the Ruby
  backtest; the `evt:trade` consumer drives `Notifications::Dispatch` (fills, signals, token expiry) and
  ActionCable UI push.
- **Live, when ready.** Enable live order placement in Go behind a feature flag. Add the `trade.outbox`
  table written in the same transaction as each order state change, drained to `evt:trade` by a goroutine
  (at-least-once for order events). Wire the token-expiry loop: Go detects 401/403 → publishes
  `broker.token_expired` → Rails notifies → user re-auths → Rails writes the new token to Redis → Go reads
  it. Validate the live path against the Zerodha sandbox before flipping the flag.
- **Backtests into Go (final step).** Port the bar-by-bar replay into `internal/backtest/` (reusing the
  Phase-3 rules + Phase-2 candles), add `POST /api/v1/backtests/{uuid}/run` + `backtest.completed` events
  and a `trade.v_backtest_results` view; point the Rails results UI at it. Backtests run on the Ruby engine
  until this step.

**Exit gate.** Shadow outputs match the monolith within tolerance; a backtest over a fixed date range stays
deterministic across the move (Go result == Ruby result); pilot live orders on your own account reconcile
cleanly; the rollback path is rehearsed.

**Go concepts.** The outbox-drain goroutine, feature flagging, bar-by-bar replay, and testcontainers
integration tests covering the full path.

---

## Sequencing rationale

- **Foundations first (Phase 1):** the command API, the `evt:trade` round-trip, and the read-only `trade.*`
  connection are stood up before any feature, so every later slice plugs into a working backbone.
- **Market data first (Phase 2):** the most self-contained slice and the part Go is built for; it unblocks
  rules, strategies, and backtests, which all need candles/LTP.
- **Rule engine before strategies (Phase 3):** strategy scans depend on the evaluator; the conformance gate
  must be green before any rule logic is trusted. It's the highest-risk port — done in isolation.
- **Simulation before live (Phases 5–6):** the whole order path is exercised end-to-end with no real money,
  so correctness is proven before the live flag is flipped.
- **Cut-over and live last (Phase 6):** shadow-running against the local monolith is the safest validation;
  traffic flips only after outputs match, and real money is enabled last.
