# TradeEqt v2 — Rails + Go Rebuild Architecture

> Companion document: [`v2-build-phases.md`](./v2-build-phases.md) — the phase-by-phase build briefs.

## Context

TradeEqt today is a Rails monolith doing everything: UI/auth/billing **and** the latency-sensitive
trading core (rule DSL, strategy scanning, order lifecycle, Zerodha WebSocket ingestion, Redis live-candle
aggregation). The goal of v2 is to split along the natural seam: **Rails = control plane (auth, authoring,
presentation); Go = trading plane (market data, rules, strategies, orders).** This is a greenfield rebuild
of the trading core in Go, alongside the existing Rails app.

This is a **personal, single-user project, built primarily to learn Go.** The architecture is sized to run
comfortably for one person on infrastructure the monolith already uses — **one Postgres, one Redis, Redis
Streams, Sidekiq, Sentry** — so the focus stays on building the Go trade-engine rather than operating a
large platform.

**Confirmed decisions:**
- **Scope of the Go service:** market-data hot path + rule engine + strategy scanning + order lifecycle.
  Rails keeps auth, authoring CRUD (screeners/strategies/backtests), dashboards, notifications, and the
  Ruby **backtest** engine (which moves to Go in the final phase — §10).
- **Go owns the instrument master and all candle data** (live + historical) and writes the `trade` schema.
- **Trading mode:** **simulation first, live later.** Build the order path live-safe (idempotency, unique
  constraints); the live phase adds the real-money reconciliation pieces.
- **Eventing via Redis Streams** — already in production for ticks, so it's a near-zero-ops event channel
  between the services.
- **One Postgres, two schemas** (`rails`, `trade`); single-writer per schema; Rails reads `trade` directly
  through read-only views.
- **asynq (Redis-backed) drives Go's jobs and the order workflow.**

**The three communication channels — pick the right one per need:**

| Need | Channel |
|---|---|
| "What is the current state?" (dashboards, history, charts) | **Read-only DB** (read-only ActiveRecord on `trade.*` views) |
| "Do this / change this" (deploy strategy, run backtest, validate rule, manual order) | **REST** (localhost command endpoints) |
| "Something happened, react now" (fill → notify, signal → push UI) | **Redis Streams** (events) |

This command/event/read separation is the same shape a larger system would use, running on infrastructure
already in place.

---

## 1. Topology

```
                         Browser (HAML UI + live-price stream)
                              │  HTML/JSON            │ WS/SSE (live LTP, push)
                              ▼                       ▼
   ┌──────────────────────────────────┐  localhost  ┌────────────────────────────────────────┐
   │  RAILS — Control Plane            │ REST cmds   │  GO "trade-engine" — Trading Plane       │
   │  (web + Sidekiq + stream consumer)│────────────▶│  (api + ws + consumer + worker + sched)  │
   │                                   │             │                                          │
   │  • Auth, sessions, OAuth UX       │             │  • Instrument master + candles (owns DB) │
   │  • Authoring CRUD: screeners,     │             │  • Rule DSL: parse/validate/eval         │
   │    strategies, backtest defs      │             │  • Strategy scheduling + entry/exit scan │
   │  • Backtests (Ruby engine)        │             │  • Order lifecycle + Zerodha broker API  │
   │  • Dashboards ────read-only AR────┼────reads───▶│  • WS ingest → Redis stream → candles    │
   │    on trade.* views               │             │  • (sim first → live later)              │
   │  • Notifications (Telegram/email) │◀──events────│                                          │
   └───────────────┬───────────────────┘ Redis Stream└───────────────┬──────────────────────────┘
                   │                                                  │
                   └──────── ONE Postgres ── rails.* schema │ trade.* schema ────────┘
                   └──────── ONE Redis ── db0 cache/LTP · db2 streams · db3 ws-coord · dbN go ──┘
       Sidekiq (Rails jobs, backtests)                       asynq (Go jobs/cron) · Sentry both sides
                                          │
                                   Zerodha (REST + WebSocket + postback webhook → Go)
```

One host, one Postgres (two schemas), one Redis (logical DBs), two deployables (Rails + Go), two job
systems (Sidekiq + asynq), Redis Streams for cross-service events, Sentry for errors. **Single-writer
rule:** every table is written by exactly one service — Go writes `trade.*`, Rails writes `rails.*`. Rails
additionally gets **read-only** access to `trade.*` through published views. Go gets the config it needs
(active strategy definitions) handed to it on the deploy command.

---

## 2. Service responsibility matrix

| Capability | Rails (control plane) | Go (trade-engine) |
|---|---|---|
| User accounts, sessions, password/Google OAuth | ✅ owns | — |
| Zerodha OAuth UX + token exchange + credential storage (encrypted) | ✅ owns | consumes token (read-only, via Redis) |
| Screener / strategy / backtest **definitions** (CRUD) | ✅ owns | consumes active copies on deploy |
| Instrument master + historical/live candles | reads (`trade.*` views) | ✅ owns DB |
| Rule DSL parse / validate / evaluate | calls Go `/rules/validate` on save | ✅ owns engine |
| Strategy scheduling + entry/exit scanning | — | ✅ owns |
| Order lifecycle, SL, trailing SL, broker calls, postbacks | — | ✅ owns |
| Market-data WebSocket + Redis candle aggregation | — | ✅ owns |
| Backtest execution | ✅ owns (Ruby engine; moves to Go — §10) | final phase |
| Dashboards / order history / live prices (presentation) | ✅ renders (reads `trade.*` views + live WS) | owns data; serves live WS |
| Notifications (Telegram, email, push) | ✅ owns | emits Redis-Stream events that trigger them |
| Admin: logs, API logs, analytics (page_visits) | ✅ owns | emits its own logs/metrics |

**Rule of thumb:** if it's user-facing config, identity, or presentation → Rails. If it's market data, rule
math, or talks to the broker on the hot path → Go.

---

## 3. Data ownership & databases

**One Postgres instance, two schemas, single writer per schema** — bounded contexts with a single writer,
at minimal operational cost. Cross-schema references use a **stable public UUID** (not the internal bigint);
no FK crosses the boundary.

**`rails` schema (Rails writes):** `users`, `sessions`, `api_configurations` (encrypted creds), `plans`,
`subscriptions`, `screeners`, `strategies`, `backtests`, `backtest_trades` *(authoring + Ruby backtest)*,
`notifications`, `page_visits`, `versions` (PaperTrail), admin tables.

**`trade` schema (Go writes):** `instruments`, `instruments_historical_candles`, `market_indices`,
`market_indices_instruments`, `trading_days`, `strategies_active` (deployed copy of strategy config),
`strategy_executions`, `rule_executions`, `rule_executions_instruments`, `orders`, `trades`,
`order_status_histories`, `order_charges`, plus the asynq tables and a set of **read-only views** (the read
contract for Rails — §4c).

**Cross-schema reference keys** (opaque values inside Go, no FK):
`user_uuid`, `api_configuration_uuid`, `strategy_uuid`, `screener_uuid`, `backtest_uuid`.

**Why the strategy definition is duplicated:** Rails is the *authoring* system of record; on **deploy**
("go live"/"go simulation") Rails calls Go's deploy command and Go persists its own `trade.strategies_active`
row — the executable copy. Go reads `trade.strategies_active` on the hot path, never `rails.strategies`.
This is deliberate CQRS-style config propagation.

---

## 4. Inter-service communication

Three channels: **REST for commands; Redis Streams for events; read-only DB reads for queries.** All run on
localhost / shared infrastructure.

### 4a. Synchronous REST — commands only (localhost, versioned `/api/v1`)

Reads go through the database, so the REST surface is **commands and synchronous validation**:

Rails → Go:
- `POST /rules/validate` — validate screener/strategy DSL on save (single source of DSL truth).
- `POST /strategies/{uuid}/deploy` · `POST /strategies/{uuid}/undeploy` — push/retire active config
  (Go copies the definition from the request into `trade.strategies_active`).
- `POST /backtests/{uuid}/run` — once backtests move to Go (final phase).
- `POST /orders/manual` — optional manual/panic actions.

The command API binds to `127.0.0.1` and requires a shared-secret header (`X-Service-Token`); both
processes run on the same host. The browser-facing live-price WS uses a short-lived JWT minted by Rails.

### 4b. Async events via Redis Streams

Go publishes state changes to Redis Streams; a small Rails consumer process reads them and reacts. This
reuses the pattern already in production for ticks (`stream:ticks` / consumer group `candle_group`,
`config/initializers/redis_streams.rb`) — `XADD` to publish, a consumer group to read, `XACK` to confirm.

**State events (Go → Rails)** — stream `evt:trade`, consumer group `rails_events`:
- order (placed/filled/partially_filled/rejected/cancelled), sl (placed/trailed/triggered),
  rule (entry_signal/exit_signal), strategy.errored, broker (token_expiring/token_expired),
  backtest (completed/failed).

Event type and a unique `event_id` ride in the stream fields; the Rails consumer **dedupes on `event_id`**
(stream delivery is at-least-once) and dispatches `Notifications::DispatchService` + ActionCable UI push.
Pending (unACKed) entries are recovered on startup — the same fault-tolerance the tick consumer already has.

Config flows the other direction as **commands**: strategy deploys are a REST call (the executable copy is
written synchronously), and broker credentials are handed over via Redis (§7).

### 4c. Read-only database access (the GET-replacement)

Rails reads Go-owned data through ActiveRecord's multi-database support, on the same Postgres instance.
Guardrails:

- **Read through published views, not raw tables.** Go maintains read-only views in the `trade` schema
  (`trade.v_orders`, `trade.v_trades`, `trade.v_strategy_executions`, `trade.v_instruments`,
  `trade.v_candles_recent`, …). These views **are the read contract** — Go can refactor its internal tables
  freely as long as the views hold their shape.
- **DB-enforced read-only role (recommended):** Rails connects as a `trade_ro` role with `GRANT SELECT` on
  the `trade` view set only — defense in depth beyond the app layer.
- **ActiveRecord wiring:** add a `trade` database entry in `database.yml` (same server, schema search-path
  `trade`); an abstract `TradeEngineRecord < ApplicationRecord` (`self.abstract_class = true`, read-only
  connection); read-only models map to the views, e.g.
  `class TradeEngine::Order < TradeEngineRecord; self.table_name = "trade.v_orders"; end`.
- **Contract test:** a Rails spec asserts the expected columns exist on each view, so a Go-side schema
  change that breaks the read contract fails CI, not production.

Events complement this: the DB answers *"what is the state,"* while `evt:trade` is the trigger for *"an
order just filled — send a Telegram and push the UI."*

---

## 5. Go service ("trade-engine") internal design

### 5a. Process types (one binary, multiple roles — mirrors today's Procfile)

| Process | Role |
|---|---|
| `api` | HTTP/REST + WS/SSE server (chi/echo); serves Rails commands + browser live-price stream |
| `ws` | Zerodha WebSocket supervisors (batched subscriptions, Redis-coordinated) |
| `consumer` | Reads `stream:ticks` (Redis Stream consumer group) → live candle aggregation; publishes `evt:trade` |
| `worker` | asynq workers: strategy scans, order lifecycle, candle flush/build |
| `scheduler` | asynq periodic/cron tasks (market-hours gated): trailing SL, broker sync, sim SL checks, flush |

Keep it a **modular monolith**: one codebase, one Go schema, separate process roles. The seam that matters
(Rails vs Go) is already drawn.

### 5b. Package layout (hexagonal / ports-and-adapters)

```
cmd/{api,ws,consumer,worker,scheduler}/main.go
internal/
  marketdata/   ws client, tick parser, stream producer/consumer, candle aggregator (Redis Lua)
  candles/      historical store + flush/build (5m→15m→day), candle loader (Redis-first, PG fallback)
  rules/        lexer → parser → AST → validator → compiler → evaluator; indicator registry
  strategy/     scheduling, entry/exit scan orchestration, execution state
  orders/       lifecycle state machine, SL/trailing, quantity calc, broker adapter port
  broker/       zerodha adapter (REST + WS + postback verify) behind a Broker interface
  events/       redis-streams publisher/consumer, event types, dedupe
  readviews/    migrations defining the trade.* read-view contract
  platform/     pgx/sqlc db, redis, asynq, config, logging (slog), sentry, auth
  api/          http handlers, dto
```

The `broker.Broker` interface (place/modify/cancel/quote/historical/trades) keeps Zerodha swappable and
makes order logic unit-testable without a live broker.

### 5c. Tech stack (recommended)

- **HTTP:** chi (stdlib-friendly) or echo. **DB:** pgx + **sqlc** (type-safe SQL, no ORM surprises).
  **Migrations:** goose. **Redis:** go-redis v9. **Jobs:** **asynq** (queues, cron, unique locks, retries).
- **WebSocket client:** coder/websocket. **Events:** Redis Streams via go-redis. **Config:** koanf/viper.
- **Logging:** stdlib `slog` (structured, matches today's `[ts][svc][sev]` format). **Errors:** Sentry
  (parity with Rails). **Metrics/tracing:** Prometheus / OpenTelemetry can be added later if desired.
- **MONEY/PRICES:** `shopspring/decimal` everywhere — **never `float64` for prices, triggers, quantities.**
  This is a correctness landmine when porting from Ruby's BigDecimal; enforce it from day one.
- **Tests:** testify + **testcontainers-go** (real Postgres/Redis in integration tests).

### 5d. Rule engine port (highest-risk component)

Today the DSL is parsed with Ruby's `Ripper` (`app/domain/trading_engine/rules/parser.rb`). In Go, build a
**lexer → Pratt parser → AST → validator → evaluator** (the grammar is small: function calls,
arithmetic/comparison/logical ops, `if/elsif/else`, top-level assignments). Indicators become a Go
`Indicator` interface + registry (`close`, `open`, `high`, `low`, `ltp`, `current_time`, `parse_time`, …),
auto-registered at init.

**Parity is the risk, not feasibility.** Mitigate with a **shared cross-language conformance suite**: a
directory of JSON fixtures `{rule, candles, context, expected_bool}`. The legacy Ruby engine
(`TradingEngine::Rules::Executor`, kept runnable as the **oracle**) and the new Go engine run the same
fixtures in CI and must agree before any strategy goes live. The candle loader keeps the Redis-first /
Postgres-fallback behavior and the `(max_offset + 1)` minimum-candle rule — note the Rails
`RedisCandleLoader` is currently bypassed by an early `return` in `rules/evaluation.rb`, so the Go port is
the chance to implement Redis-first cleanly.

Because the engine lives only in Go, **Rails validates rules by calling `POST /rules/validate`** on
screener/strategy save — one DSL implementation, no drift.

### 5e. Market-data pipeline (the part Go is built for)

`ws` process subscribes (single Zerodha account — §7) to instruments Go owns → normalizes ticks →
`XADD stream:ticks`. `consumer` reads via consumer group `candle_group`, updates in-progress candle hashes +
sorted sets in Redis (port the existing Lua scripts; bucket math `floor(ts/300)*300` etc.), and writes
`ltp:{instrument_id}`. `scheduler` flushes closed 5m candles to Postgres, then builds 15m/day. Browser live
prices are served by `api` over WS/SSE (short-lived token minted by Rails) — **the hot path stays entirely
within Go and Redis.**

### 5f. Order workflow on asynq

Model the lifecycle as discrete asynq tasks over an `orders` state machine persisted in `trade`:
`entry.execute → (postback/sync) fill → sl.create → sl.adjust → sl.trail(cron) → exit.execute →
cancel_parent / cancel_orphaned_sl`. Periodic cron tasks (market-hours gated, 09:00–15:30 IST):
trailing SL, broker order sync, simulation SL-trigger checks. **Idempotency** via the existing client tag
(= order id) + a unique constraint on `(execution_id, instrument_id, transaction_type, stop_loss)` and
asynq unique locks. Zerodha **postbacks hit Go directly** (`POST /broker/postback/{user_public_uid}`,
checksum-verified) and enqueue a process task. HWM for trailing SL stays in Redis
(`trailing_sl:hwm:{order_id}`, 8h TTL). Every state change publishes an `evt:trade` event (order/sl).

Run **simulation mode** fully first. The **live phase** adds an at-least-once safety net for the order
events that must not be lost: a small `trade.outbox` table written in the same transaction as the order
state change, drained to `evt:trade` by a goroutine.

---

## 6. Rails service internal design

Stays a Rails 8 + HAML app, smaller in scope: auth, authoring CRUD for screeners/strategies/backtests,
dashboards, admin, notifications, and the Ruby backtest engine. New/changed pieces:

- **Read-only Go DB connection** (§4c): a `trade` database entry in `database.yml` (same server) +
  `TradeEngineRecord` abstract model + read-only models mapped to the `trade.*` views. Dashboards/history/
  charts query these views directly. (Live *prices* come over the Go WS/SSE.)
- **Go API client** (Faraday) for the **command** calls (`/rules/validate`, deploy/undeploy, manual order)
  with timeouts and retries; injects the `X-Service-Token` header; targets localhost.
- **Redis-Streams consumer process** subscribing to `evt:trade` (consumer group `rails_events`) to dispatch
  `Notifications::DispatchService` and push live UI updates (ActionCable). Dedupes on `event_id`.
- **Validation on save** calls Go `/rules/validate`; show DSL errors inline.
- **OAuth + credential store** (§7) — Rails owns the user-facing broker connection flow; on token refresh it
  writes the access token to shared Redis for Go to read.
- **Backtests run on the Ruby engine** (`Backtest::RunnerService`, which drives
  `TradingEngine::Rules::Executor` bar-by-bar) until the Go engine is proven, then move to Go (§10).
- Sidekiq handles Rails-side concerns (emails, exports, the Ruby backtest run).

---

## 7. Credentials, OAuth & the market-data feed

A single Zerodha account serves **both** market data and order placement (there is one user).

- **Rails owns the Zerodha OAuth UX** (browser redirect to Kite, callback), performs the
  `request_token → access_token` exchange (once-daily, not hot-path), and stores `api_key/secret/access_token`
  **encrypted** in `api_configurations`.
- **Rails writes the fresh access token to shared Redis** on refresh (TTL aligned to Zerodha's ~6 AM IST
  expiry). **Go reads it from Redis** for broker REST calls and the trading/market-data WS.
- **Token-expiry loop:** Go hits the broker, so Go detects expiry (401/403) → publishes an `evt:trade`
  `broker.token_expired` event → Rails consumer notifies the user → user re-logs in → Rails writes the new
  token to Redis → Go picks it up.

---

## 8. Caching — what Go keeps in Redis

Go keeps a small Redis-backed (with in-memory hot copy) cache of the reference data it needs:

| Cached in Go Redis | Source | Refreshed by |
|---|---|---|
| Active strategy configs | Rails deploy | the deploy REST command (written to `trade.strategies_active`; hot copy in Redis) |
| Zerodha access token | Rails | Rails writes on refresh + daily TTL |

Instruments, trading calendar, and candles are **owned by Go**, so they live in Go's own schema (with a hot
Redis layer for LTP/recent candles) rather than being cached from Rails.

---

## 9. Cross-cutting best practices

- **Service-to-service auth:** the command API binds to `127.0.0.1` with a shared-secret header
  (`X-Service-Token`). The browser-facing live-price WS uses a short-lived JWT minted by Rails. The read
  connection uses the `trade_ro` Postgres role.
- **Contracts, tested:** the **`trade.*` views** are the read contract (Rails column-presence spec); the
  localhost command API is covered by direct request specs. A break fails CI, not production.
- **Idempotency everywhere money moves:** client order tags, unique DB constraints, idempotency keys on
  command endpoints, dedupe on event UUIDs. At-least-once stream delivery means consumers tolerate replays.
- **Resilience:** timeouts + retries with jittered backoff on every Rails→Go command. Graceful degradation:
  if Go's command API is down, Rails still serves dashboards from the `trade` views and disables write
  actions with a clear banner.
- **Observability:** keep the existing structured per-job/per-service log format; `slog` in Go; Sentry both
  sides. Prometheus/OpenTelemetry are available as later additions.
- **Money & time:** decimal types only for prices/quantities; centralize **IST** handling and market-hours
  gating in one module per service; store timestamps in UTC, render IST.
- **Schema migrations:** each service owns and runs its own migrations (goose for Go, ActiveRecord for
  Rails). A change to a Go table behind a `trade.*` view is a backward-compatible **expand → migrate →
  contract** rollout.
- **Secrets:** Zerodha keys, the service token, DB creds via Rails credentials / Kamal secrets.
- **Testing pyramid:** Go unit tests (rules, quantity calc, SL math) + testcontainers integration
  (PG/Redis) + the cross-language DSL conformance suite + recorded-tick replay for the candle pipeline +
  broker adapter tested against a **mock/sandbox** before live + the `trade.*` view contract spec.
- **Deployment:** keep **Kamal**; one accessory set (Postgres + Redis) shared by both services. Separate
  health/readiness probes per Go process role.

---

## 10. Key risks & mitigations

| Risk | Mitigation |
|---|---|
| **DSL semantic drift** (Ruby `Ripper` → Go parser) | Shared JSON conformance fixtures run against both engines in CI; gate go-live on agreement |
| **Backtests and the rule-engine move** | `Backtest::RunnerService` drives the same `TradingEngine::Rules::Executor` bar-by-bar. Backtests run on the Ruby engine (the conformance oracle) during the migration and move into Go as the final phase, reusing the rules + candles Go then owns |
| **Rails ↔ Go schema coupling** (direct read) | Read only through the `trade.*` view contract; column-presence contract test in CI; expand/contract changes |
| **Order correctness** | Go owns the *entire* order path end-to-end; idempotency keys + unique constraints; broker sandbox tests; sim before live |
| **Live-price hot path latency** | Browser ↔ Go WS/SSE directly; Redis-first candle reads |
| **Lost broker postbacks** | Postback → Go enqueues durable asynq task; `SyncFromBroker` cron as reconciliation backstop |
| **Float rounding on money** | `shopspring/decimal` enforced; review rule banning float for price fields |

---

## 11. Implementation plan

The phase-by-phase build briefs live in their own document: [`v2-build-phases.md`](./v2-build-phases.md).

---

## 12. Verification (per milestone)

- **Read contract test:** the `trade.*` view column-presence spec fails CI on a break.
- **DSL conformance:** `go test ./internal/rules/...` + the Ruby fixture runner must both pass the shared
  `{rule, candles, context, expected}` corpus.
- **Pipeline replay:** feed a recorded `stream:ticks` capture through `consumer` in a testcontainers Redis;
  assert 5m/15m/day candles and `ltp:*` match golden output.
- **Order lifecycle (sandbox):** drive place→fill→SL→trail→exit against the broker mock/sandbox; assert
  idempotency by replaying postbacks and duplicate task runs (no double orders), and that the order/sl
  events land on `evt:trade`.
- **End-to-end smoke:** author a strategy in Rails → `/rules/validate` passes → deploy → Go scans →
  simulated entry/exit publish `evt:trade` → Rails consumer fires Telegram **and** the dashboard (read from
  the `trade` views) shows the order.
- **Backtest:** the Ruby backtest stays deterministic during the migration; once moved to Go, the same
  fixed-range run matches the Ruby output.
- **Local dev:** one `docker compose` (one Postgres, one Redis) + `foreman`/`overmind` running Rails procs
  and the Go process roles; one-command boot.
