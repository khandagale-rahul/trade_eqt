# Orders Module

Automated order lifecycle management — from strategy-driven creation through broker execution to trade settlement. Handles entry orders, exit orders, stop-loss protection, simulation fills, and real-time status synchronization with Zerodha.

---

## Table of Contents

1. [Concepts](#concepts)
2. [Order Lifecycle](#order-lifecycle)
3. [End-to-End Flow](#end-to-end-flow)
4. [Models](#models)
5. [Services](#services)
6. [Background Jobs](#background-jobs)
7. [Broker Integration (Zerodha)](#broker-integration-zerodha)
8. [Simulation Mode](#simulation-mode)
9. [Stop-Loss Mechanism](#stop-loss-mechanism)
10. [Trailing Stop-Loss](#trailing-stop-loss)
11. [Status Synchronization](#status-synchronization)
12. [Notifications](#notifications)
13. [Idempotency and Safety](#idempotency-and-safety)
14. [Edge Cases and Gaps](#edge-cases-and-gaps)
15. [Specs](#specs)
16. [Related Modules](#related-modules)

---

## Concepts

### Order Types

| Type | Zerodha API | Description | Required Fields |
|------|-------------|-------------|-----------------|
| `market` | `MARKET` | Executes at current market price | quantity |
| `limit` | `LIMIT` | Executes at specified price or better | quantity, price |
| `sl` | `SL` | Triggers at a price, then executes at limit | quantity, trigger_price, price |
| `sl_m` | `SL-M` | Triggers at a price, then executes as market | quantity, trigger_price |

### Product Types

| Type | Zerodha API | Description | Square-Off |
|------|-------------|-------------|------------|
| `intraday` | `MIS` | Margin Intraday Squareoff | Auto squared off by broker ~3:20 PM |
| ~~`delivery`~~ | ~~`CNC`~~ | ~~Cash and Carry (delivery)~~ | *Not yet active (commented out)* |

**Note:** The adapter also maps `"normal" => "NRML"` (for F&O overnight positions) but there is no corresponding enum value in the Order model yet.

### Validity Types

| Type | Description |
|------|-------------|
| `day` | Valid for the current trading session only |
| `ioc` | Immediate or Cancel |
| ~~`ttl`~~ | ~~Time-to-live in minutes~~ | *Not yet active* |

### Position Types (Strategy-Level)

| Type | Entry = | Exit = |
|------|---------|--------|
| `long` | BUY | SELL |
| `short` | SELL | BUY |

### Order Roles

- **Entry order**: `parent_order_id` is `nil`. Created when entry rules match.
- **Exit order**: `parent_order_id` points to its entry order. Created when exit rules match.
- **Stop-loss order**: An exit order with `stop_loss: true`. Auto-created when an entry order completes (if enabled on the strategy).

---

## Order Lifecycle

```
                                ┌──────────────┐
                    Created in  │              │  Sent to broker via
                    database    │   pending    │  PlaceService
                   ─────────── │              │ ──────────────────┐
                                └──────────────┘                  │
                                                                  ▼
                                                         ┌──────────────┐
                                        Broker accepted  │              │
                                        the request      │   placed     │
                                                         │              │
                                                         └──────┬───────┘
                                                                │
                                           ┌────────────────────┼────────────────────┐
                                           │                    │                    │
                                           ▼                    ▼                    ▼
                                  ┌──────────────┐   ┌───────────────────┐  ┌──────────────┐
                  Acknowledged    │              │   │                   │  │              │
                  on exchange     │    open      │   │ trigger_pending   │  │  rejected    │
                                  │              │   │  (SL-M waiting)   │  │              │
                                  └──────┬───────┘   └───────┬───────────┘  └──────────────┘
                                         │                   │
                                         │     Trigger hit   │
                                         │◄──────────────────┘
                                         │
                               ┌─────────┼─────────┐
                               │                    │
                               ▼                    ▼
                      ┌──────────────┐     ┌──────────────┐
                      │              │     │              │
                      │  completed   │     │  cancelled   │
                      │              │     │              │
                      └──────────────┘     └──────────────┘
```

**Terminal statuses**: `completed`, `rejected`, `cancelled`

**Active statuses** (order is still alive): `pending`, `placed`, `open`, `trigger_pending`

---

## End-to-End Flow

This section traces the complete lifecycle of an order for a **live, long position strategy with stop-loss enabled**. Each numbered step references the service or job responsible.

### Phase 1: Strategy Triggers Order Creation

```
ScheduleExecutionJob (cron, every 5 min during market hours)
  │
  ├── creates/finds today's Strategies::Execution
  │
  ├── enqueues ScanEntryRuleJob(execution_id)
  │
  └── enqueues ScanExitRuleJob(execution_id)
```

### Phase 2: Entry Rule Match → Order Created

```
ScanEntryRuleJob
  │
  ├── evaluates entry_rule against Strategy#instruments_to_scan
  │
  ├── creates RuleExecution (system_tag: "entry_rule")
  │   └── bulk-inserts RuleExecutions::Instrument records
  │
  └── enqueues Orders::EntryExecutionJob(execution_id, rule_exec_id, instrument_ids)
```

### Phase 3: Entry Order Placed on Exchange

```
EntryExecutionJob (inherits BaseExecutionJob)
  │
  ├── validates OAuth token (live mode only)
  │
  ├── EntryOrderCreator.call(...)
  │   ├── locks execution record (pessimistic)
  │   ├── enforces daily_max_entry cap
  │   ├── prefetches LTPs from Redis if entry_order_type ∈ {limit, sl, sl_m}
  │   └── Order.find_or_create_by(...) for each instrument
  │       order_type: strategy.entry_order_type, product_type: intraday, transaction_type: buy
  │       price/trigger_price set based on LTP + entry_order_type (see EntryOrderCreator)
  │
  └── for each new order: PlaceService.call(order)
      ├── validates order (pending? no broker_order_id? valid?)
      ├── validates API config (authorized? token not expired?)
      ├── ZerodhaAdapter.place_order(order)
      │   └── POST /api/orders/regular → receives broker_order_id
      ├── order.update!(status: "placed", broker_order_id: ..., placed_at: ...)
      └── creates OrderNotification (Telegram)
```

### Phase 4: Broker Confirms Fill (Postback)

```
Zerodha sends POST /zerodha/postback/:user_id/:api_config_id
  │
  ├── PostbackController
  │   ├── parse JSON body
  │   ├── find ApiConfiguration
  │   ├── verify checksum: SHA256(order_id + order_timestamp + api_secret)
  │   └── enqueues ProcessPostbackJob(api_config_id, postback_data)
  │
  └── ProcessPostbackJob → PostbackHandler.call(...)
      ├── find order by broker_order_id + api_configuration
      ├── StatusMapper: "COMPLETE" → "completed"
      ├── order.update!(status, filled_quantity, average_price, ...)
      │
      ├── after_commit callback #1: record_status_change
      │   └── creates Orders::StatusHistory (pending → placed → completed)
      │
      ├── after_commit callback #2: schedule_sl_adjustment_if_filled
      │   └── enqueues AdjustExitQuantityJob(order.id) ← (if entry + filled_quantity > 0 + SL active)
      │       → creates SL order if none exists; adjusts SL quantity if one does
      │
      ├── enqueues SyncTradesJob(order.id) ← (filled_quantity increased)
      │
      └── creates OrderNotification: "Order COMPLETED: BUY 10/10 RELIANCE @ avg 2500.0"
```

### Phase 5: Stop-Loss Order Auto-Created

```
AdjustExitQuantityJob (enqueued by schedule_sl_adjustment_if_filled after_commit)
  │
  ├── guard: entry_order? && not cancelled? && filled_quantity > 0 && strategy.stop_loss_active?
  ├── guard: no completed exit exists for this instrument+execution
  │
  ├── no active SL exists → create_and_place_sl
  │   ├── StopLossOrderCreator.call(entry_order)
  │   │   ├── sl_level = avg_price × (1 − stop_loss_pct / 100)  [long]
  │   │   │            = avg_price × (1 + stop_loss_pct / 100)  [short]
  │   │   ├── rounds sl_level to tick size (floor for long, ceil for short)
  │   │   ├── sets price/trigger based on strategy.exit_order_type (market/limit/sl_m/sl)
  │   │   └── Order.find_or_create_by(execution, instrument, exit_txn_type, stop_loss: true)
  │   │       quantity: filled_quantity
  │   │
  │   ├── Live: PlaceService.call(sl_order)
  │   │   └── on PlacementError: logs + Sentry, does NOT re-raise
  │   │       (pending SL stays in DB → recovered by ScanExitRuleJob.recover_pending_sl_orders)
  │   │
  │   └── Simulation: sl_order.update!(status: "trigger_pending")
  │       → monitored by Simulation::CheckSlTriggersJob
  │
  ├── active SL exists → adjust_sl_quantity to match entry_order.filled_quantity
  │   (see AdjustExitQuantityJob in Background Jobs for detail)
  │
  └── if strategy.trailing_sl_active? → seed trailing HWM in Redis:
      trailing_sl:hwm:{sl_order.id} = entry_order.average_price (TTL: 8h)
```

### Phase 6: Exit Rule Match → Exit Order or SL Conversion

```
ScanExitRuleJob (next cron cycle)
  │
  ├── recover_pending_sl_orders(execution)  ← retries any pending SL orders
  │
  ├── instruments_pending_exit  ← instruments with completed entry where:
  │                                - no rule-based exit (stop_loss: false) is in-flight
  │                                - no exit of any kind (SL or rule-based) has completed
  │                                Active SL-only orders do NOT block exit scanning
  │
  ├── evaluates exit_rule against those instruments
  │
  └── enqueues ExitExecutionJob(execution_id, rule_exec_id, instrument_ids)

ExitExecutionJob → ExitOrderCreator.call(...)
  │
  ├── prefetches LTPs from Redis if exit_order_type ∈ {limit, sl, sl_m}
  │
  ├── for each instrument:
  │   ├── if active SL order exists → ConvertToMarketService(quantity: entry_order.filled_quantity)
  │   │   ├── modify at broker: order_type → MARKET, trigger_price: 0
  │   │   │   (+ quantity if filled_quantity ≠ SL order quantity)
  │   │   └── update local: order_type: :market, trigger_price: nil
  │   │       (+ quantity if filled_quantity ≠ SL order quantity)
  │   │
  │   └── else → Order.find_or_create_by(exit_txn_type, parent_order: entry_order)
  │       order_type: strategy.exit_order_type
  │       price/trigger set from LTP + exit_order_type (see ExitOrderCreator)
  │       └── PlaceService.call(exit_order)
  │
  └── Zerodha postback → completed → trade settled
```

### Phase 7: Trade Records Synced

```
SyncTradesJob (triggered after filled_quantity increases)
  │
  └── SyncTradesService.call(order)
      ├── ZerodhaAdapter.fetch_trades(order)
      │   └── GET /orders/:broker_order_id/trades
      └── for each trade: find_or_create Trade record
          (reference_number, price, quantity, traded_at, broker_data)
```

### Phase 8: Charges Synced (post-market)

```
Orders::SyncChargesJob (cron: 3:35 PM IST, weekdays)
  │
  ├── Query completed today's orders with broker_order_id, no charge yet
  ├── Group by api_configuration_id
  └── For each group:
      ├── POST /charges/orders (batch — one call per api_configuration)
      └── For each order: create Orders::Charge record
          (brokerage, transaction_tax, exchange_turnover_charge,
           sebi_turnover_charge, clearing_charge, stamp_duty,
           gst breakdown, total, broker_data)
```

---

## Models

### Order (`app/models/order.rb`)

Audited with `paper_trail` — all changes are versioned.

**Associations**:
- `belongs_to :user`
- `belongs_to :instrument`
- `belongs_to :api_configuration`
- `belongs_to :strategy, optional: true`
- `belongs_to :strategies_execution, optional: true`
- `belongs_to :rule_executions_instrument, optional: true`
- `belongs_to :parent_order (self-ref), optional: true` — links exit/SL orders to their entry order
- `has_many :child_orders (self-ref)` — entry order's exit orders
- `has_many :status_histories`
- `has_many :trades`
- `has_many :order_notifications (as: :notifiable)`

**Enums**:
- `transaction_type`: buy: 1, sell: 2
- `order_type`: market: 1, limit: 2, sl: 3, sl_m: 4
- `product_type`: intraday: 1 *(delivery: 2 commented out)*
- `validity`: day: 1, ioc: 2 *(ttl: 3 commented out)*
- `exchange`: nse: 1, bse: 2

**Validations**:
- `transaction_type, order_type, product_type, quantity, exchange, validity` — required
- `quantity` — integer, > 0
- `price` — required when `order_type_limit?` or `order_type_sl?`
- `trigger_price` — required when `order_type_sl_m?` or `order_type_sl?`
- `disclosed_quantity` — >= 0, allow nil
- `tag` — max 20 characters (Zerodha limit: 20 alphanumeric chars)

**Scopes**:
- `.active` — status in `[pending, placed, open, trigger_pending]`
- `.completed` — status = `completed`
- `.failed` — status in `[rejected, cancelled]`
- `.for_strategy(id)` — by strategy_id
- `.today` — created today

**After-Commit Callbacks** (on update):
1. `record_status_change` — fires when `status` changes; creates `Orders::StatusHistory` with from/to status, timestamp
2. `schedule_sl_adjustment_if_filled` — fires when `filled_quantity` or `status` changes; if entry order has fills and `strategy.stop_loss_active?` (live or simulation with SL enabled), enqueues `AdjustExitQuantityJob`
3. `cancel_parent_entry_if_exit_completed` — fires when a non-SL exit order completes and `strategy.active_mode?`; enqueues `CancelParentEntryJob` to cancel any remaining active quantity on the parent entry order
4. `cancel_orphaned_sl_if_entry_cancelled` — fires when an entry order is cancelled and had partial fills and `strategy.stop_loss_active?`; enqueues `CancelOrphanedSlJob` to cancel the active SL order that no longer has a position to protect
5. `trigger_residual_exit_if_needed` — fires when a stop-loss exit order completes and `strategy.live?`; enqueues `PlaceResidualExitJob` to place a market exit for any residual quantity not covered by the SL fill

**Key Methods**:
- `entry_order?` — `parent_order_id.nil?`
- `exit_order?` — `parent_order_id.present?`
- `fully_filled?` / `partially_filled?` — compare filled_quantity vs quantity
- `paired_order` — returns parent or first child (the other side of the trade)
- `realized_pnl` — `(sell_avg - buy_avg) × min(buy_filled, sell_filled)` (gross, before charges)
- `net_pnl` — `realized_pnl - own_charges - paired_order_charges`; returns `nil` if `realized_pnl` is nil (i.e. no paired order or missing prices)

**Unique Constraint**: `(strategies_execution_id, instrument_id, transaction_type)` WHERE `strategies_execution_id IS NOT NULL AND status NOT IN ('cancelled', 'rejected')` — prevents duplicate active orders at the database level while allowing re-creation after cancellation or rejection.

### Orders::StatusHistory (`app/models/orders/status_history.rb`)

Audit trail of every status change.

| Column | Description |
|--------|-------------|
| `order_id` | FK to order |
| `from_status` | Previous status |
| `to_status` | New status |
| `status_message` | Broker-provided reason (rejections, cancellations) |
| `changed_at` | Timestamp of the change |
| `raw_postback` | Full postback payload (jsonb) |

### Trade (`app/models/trade.rb`)

Individual fill records from the exchange.

| Column | Description |
|--------|-------------|
| `order_id` | FK to order |
| `reference_number` | Broker's trade ID (used for idempotent upsert) |
| `exchange_reference_number` | Exchange-level trade ID |
| `quantity` | Filled quantity for this trade |
| `price` | Fill price |
| `transaction_type` | buy / sell |
| `traded_at` | Timestamp of fill |
| `broker_data` | Full raw trade data (jsonb) |

### Orders::Charge (`app/models/orders/charge.rb`)

Per-order broker and statutory charges fetched post-market via `SyncChargesJob`. 1:1 with Order (unique index on `order_id`).

All monetary columns are `decimal(12, 4)` to handle sub-paisa values (e.g. SEBI turnover fee).

| Column | Description |
|--------|-------------|
| `order_id` | FK to order (unique) |
| `brokerage` | Broker commission |
| `transaction_tax` | STT (equity) or CTT (commodities) |
| `transaction_tax_type` | `"stt"` or `"ctt"` |
| `exchange_turnover_charge` | Exchange transaction charge (includes clearing for Zerodha) |
| `sebi_turnover_charge` | SEBI regulatory fee |
| `clearing_charge` | Clearing charge (0 for Zerodha, may be non-zero for other brokers) |
| `stamp_duty` | State stamp duty |
| `gst_igst` / `gst_cgst` / `gst_sgst` | GST components |
| `gst_total` | Total GST |
| `total` | Sum of all charges |
| `broker_data` | Raw API response (jsonb) — preserves all broker-specific fields |

Schema is broker-agnostic: STT/CTT, exchange turnover, SEBI fee, and stamp duty are SEBI-mandated charges that all Indian brokers collect. `clearing_charge` is separated out because some brokers (e.g. Upstox, Angel One) report it separately; Zerodha bundles it into `exchange_turnover_charge`.

---

## Services

### Orders::PlaceService (`app/services/orders/place_service.rb`)

Submits an order to the broker.

**Preconditions**: order must be `pending`, no `broker_order_id`, API config authorized and token not expired.

**Flow**: validate → resolve adapter → `adapter.place_order(order)` → on success: update order to `placed` + notification → on failure: update to `rejected` + notification + raise `PlacementError`.

### Orders::CancelService (`app/services/orders/cancel_service.rb`)

Cancels an active order on the exchange.

**Cancellable statuses**: `placed`, `open`, `trigger_pending`

**Preconditions**: must have `broker_order_id`, API config authorized and token not expired.

### Orders::ModifyService (`app/services/orders/modify_service.rb`)

Modifies an open order on the exchange.

**Modifiable statuses**: `open`, `trigger_pending`

**Modifiable fields**: `quantity`, `price`, `trigger_price`, `order_type`, `validity`, `disclosed_quantity`

### Orders::EntryOrderCreator (`app/services/orders/entry_order_creator.rb`)

Creates entry orders for matched instruments. Includes `Orders::StopLoss::PriceCalculator`.

**Key behaviors**:
- Acquires pessimistic lock on the execution record
- Enforces `strategy.daily_max_entry` cap (default: 5)
- **Quantity mode dispatch**: behavior depends on `strategy.quantity_mode`:
  - `fixed` — uses `strategy.quantity` directly; LTP still fetched if order type requires it
  - `margin_based` — fetches LTP from Redis (`ltp:{instrument_id}`), computes `qty = floor(max_margin_per_order / ltp)`. Skips order if LTP unavailable or `qty <= 0`
  - `margin_capped` — fetches LTP, computes `qty = min(strategy.quantity, floor(max_margin_per_order / ltp))`. Skips order if LTP unavailable or `qty <= 0`
- **Price/trigger by `entry_order_type`** (all require LTP from Redis; skips order if unavailable):

  | Type | Long (BUY) | Short (SELL) |
  |------|-----------|--------------|
  | `market` | — | — |
  | `limit` | `price = ltp × 1.001` (rounded down to tick) | `price = ltp × 0.999` (rounded up to tick) |
  | `sl_m` | `trigger = ltp × 1.001` (rounded up) | `trigger = ltp × 0.999` (rounded down) |
  | `sl` | `trigger = ltp × 1.001`; `price = trigger × 1.001` (both rounded up) | `trigger = ltp × 0.999`; `price = trigger × 0.999` (both rounded down) |

- Uses `find_or_create_by` + `RecordNotUnique` rescue for idempotency
- Returns only newly created orders (skips duplicates)

### Orders::ExitOrderCreator (`app/services/orders/exit_order_creator.rb`)

Creates rule-based exit orders or converts existing SL orders when exit rules fire. Includes `Orders::StopLoss::PriceCalculator`.

**Key behaviors**:
- Acquires pessimistic lock on the execution record
- If an active SL order exists for the instrument → calls `ConvertToMarketService` instead of creating a new exit order
- Links exit order to its entry order via `parent_order`
- Derives `transaction_type` from entry order (buy→sell, sell→buy)
- Uses `strategy.exit_order_type` for the exit order type (not copied from entry order)
- **Price/trigger by `exit_order_type`** (limit/sl/sl_m require LTP from Redis; skips order if unavailable):

  | Type | Long exit (SELL) | Short exit (BUY) |
  |------|-----------------|-----------------|
  | `market` | — | — |
  | `limit` | `price = ltp × 0.999`, rounded down to tick | `price = ltp × 1.001`, rounded up to tick |
  | `sl_m` | `trigger = ltp × 0.999`, rounded down to tick | `trigger = ltp × 1.001`, rounded up to tick |
  | `sl` | `trigger = ltp × 0.999` (down); `price = trigger × 0.995` (down) | `trigger = ltp × 1.001` (up); `price = trigger × 1.005` (up) |

  All values rounded to the instrument's tick size via `PriceCalculator`. Falls back to 2-decimal rounding if `tick_size` is nil or zero.

- `product_type`, `user`, and `api_configuration` are copied from the entry order
- Uses `find_or_create_by` for idempotency

### Orders::StopLoss::Hwm (`app/services/orders/stop_loss/hwm.rb`)

Constants module for the trailing stop-loss high-water mark Redis key:

- `KEY` — lambda `(order_id) → "trailing_sl:hwm:#{order_id}"` — constructs the Redis key for a given SL order
- `TTL` — `8.hours.to_i` — expiry applied on every write

Used by `AdjustExitQuantityJob` (seeding), `TrailingStopLossJob` (read/write), and any place that needs the canonical key format or TTL.

### Orders::StopLoss::PriceCalculator (`app/services/orders/stop_loss/price_calculator.rb`)

Shared module included by `EntryOrderCreator`, `ExitOrderCreator`, `StopLossOrderCreator`, and `TrailingStopLossJob`. Provides three methods:

- `round_to_tick(price, tick_size:, long:)` — floors to nearest tick for long positions, ceils for short. Falls back to 2-decimal rounding if `tick_size` is nil or zero. Uses `BigDecimal` arithmetic internally to avoid floating-point precision errors (e.g. `299.7 / 0.05` in Float gives `5993.999...`).
- `round_trigger_to_tick(price, tick_size:, long:)` — inverts the direction (ceil for long, floor for short), used when rounding trigger prices where the favourable direction is opposite to limit prices.
- `calculate_sl_limit_price(trigger_price, tick_size:, long:)` — computes the limit leg of an `sl` order: `trigger × 0.995` (SELL) or `trigger × 1.005` (BUY), rounded to tick via `round_to_tick`.

### Orders::StopLossOrderCreator (`app/services/orders/stop_loss_order_creator.rb`)

Creates a stop-loss exit order after an entry order completes. Includes `Orders::StopLoss::PriceCalculator`.

**SL level calculation** (the price/trigger anchor):
- Long: `average_price × (1 − stop_loss_percentage / 100)`, floored to tick size
- Short: `average_price × (1 + stop_loss_percentage / 100)`, ceiled to tick size
- Falls back to 2-decimal rounding if tick size is unavailable

**Price/trigger by `exit_order_type`**:

| Type | trigger_price | price |
|------|--------------|-------|
| `market` | — | — |
| `limit` | — | `sl_level` |
| `sl_m` | `sl_level` | — |
| `sl` | `sl_level` | Long: `sl_level × 0.995`; Short: `sl_level × 1.005` |

**Other order attributes**: `stop_loss: true`, `quantity: filled_quantity` (from entry order)

### Orders::StopLoss::ConvertToMarketService (`app/services/orders/stop_loss/convert_to_market_service.rb`)

Converts an active SL order to a market order (when exit rules match before stop-loss triggers). Optionally resizes the order quantity in the same operation.

**Signature**: `call(order:, quantity: nil)`

**Flow**: if on exchange (`placed/open/trigger_pending`) → modify at broker (`order_type: MARKET, trigger_price: 0`; also includes `quantity` if it differs from the current SL order quantity) → update local order: `order_type: :market`, `trigger_price: nil` (plus `quantity` if adjusted). Note: `stop_loss` flag is **not** cleared locally — the order remains associated with the SL slot.

**Quantity adjustment**: only applied when `quantity` is non-nil **and** differs from `sl_order.quantity`. This allows `ExitOrderCreator` to atomically resize the SL to match `entry_order.filled_quantity` during the conversion, avoiding a separate `AdjustExitQuantityJob` step.

### Orders::PostbackHandler (`app/services/orders/postback_handler.rb`)

Processes incoming postback data from the broker.

**Flow**: find order → map status → update order fields → sync trades if filled → dispatch notification if status changed.

### Orders::StatusMapper (`app/services/orders/status_mapper.rb`)

Maps broker-specific status strings to internal statuses.

| Zerodha Status | Internal Status | Meaning |
|---|---|---|
| `COMPLETE` | `completed` | Order fully filled |
| `OPEN` | `open` | Live on exchange |
| `REJECTED` | `rejected` | Broker/exchange rejected |
| `CANCELLED` | `cancelled` | User or system cancelled |
| `TRIGGER PENDING` | `trigger_pending` | SL-M waiting for trigger |
| `OPEN PENDING` | `placed` | Pending exchange registration |
| `VALIDATION PENDING` | `placed` | Awaiting RMS checks |
| `PUT ORDER REQ RECEIVED` | `placed` | Request acknowledged |
| `MODIFY PENDING` | `open` | Modification in progress |
| `CANCEL PENDING` | `open` | Cancellation in progress |
| `AMO REQ RECEIVED` | `placed` | After-market order acknowledged |
| *(unknown)* | `pending` | Fallback |

### Orders::SyncTradesService (`app/services/orders/sync_trades_service.rb`)

Fetches individual trade (fill) records from the broker and saves them locally.

**Idempotency**: uses `find_by(reference_number)` before creating — no duplicates.

### Orders::SyncFromBrokerService (`app/services/orders/sync_from_broker_service.rb`)

Polls the broker for the latest status of a single order. Used as a safety net for missed postbacks.

**Flow**: fetch order detail → compare status and filled_quantity → update if changed → sync trades → dispatch notifications.

### Orders::OrderLogger (`app/services/orders/order_logger.rb`)

Async logging facade. Enqueues `Orders::WriteLogJob` to append a structured audit event to the `OrderLog` MongoDB document for an order. All errors are swallowed so Redis/Sidekiq failures never interrupt the trading engine.

**No-op** for simulation orders (`strategy.live?` guard). Live orders only.

**Usage** (called internally by `PlaceService`, `CancelService`, `ModifyService`, `AdjustExitQuantityJob`, etc.):

```ruby
Orders::OrderLogger.log(
  order:      order,
  event_type: "order_placed",
  source:     "Orders::PlaceService",
  message:    "Order placed at broker",
  data:       { broker_order_id: "ABC123" },
  error:      nil  # optional: Exception, Hash, or String
)
```

### Orders::Simulation::FillService (`app/services/orders/simulation/fill_service.rb`)

Instantly fills orders in simulation mode using LTP prices.

**Price source**: Redis (`ltp:{instrument_id}`) with fallback to Zerodha Quote LTP API.

**Behavior**: marks all orders as `completed` with `average_price = LTP`, `filled_quantity = quantity`. After-commit callbacks fire — including `schedule_sl_adjustment_if_filled`, which enqueues `AdjustExitQuantityJob` if `strategy.stop_loss_active?`. For simulation, `AdjustExitQuantityJob` creates the SL order and sets it to `trigger_pending` (no broker call).

### Orders::Adapters::Base (`app/services/orders/adapters/base.rb`)

Abstract base class for broker adapters. Defines the interface that all adapters must implement:

| Method | Description |
|--------|-------------|
| `place_order(order)` | Submit a new order to the broker |
| `modify_order(order, params)` | Modify an existing open order |
| `cancel_order(order)` | Cancel an active order |
| `fetch_trades(order)` | Retrieve fill records for an order |
| `find_order_by_tag(tag)` | Look up a broker order by its tag (used for reconciliation) |
| `build_payload(order)` | Build the request payload for the broker API |

All methods raise `NotImplementedError` by default. `MAX_MODIFICATIONS = 28` is defined here as a shared constant (Zerodha enforces a modification limit per order per session).

### Orders::Adapters::ZerodhaAdapter (`app/services/orders/adapters/zerodha_adapter.rb`)

Translates between internal order representation and Zerodha API format.

**Mappings**:
- Product: `intraday → MIS`, `delivery → CNC`, `normal → NRML`
- Order type: `market → MARKET`, `limit → LIMIT`, `sl → SL`, `sl_m → SL-M`

**Methods**: `place_order`, `modify_order`, `cancel_order`, `fetch_trades`

All orders are placed as `variety: "regular"` by default (read from `broker_params["variety"]`).

**`build_modify_payload` details**: Uses `params.key?(:trigger_price)` to distinguish between explicitly passing `nil`/`0` (to clear/zero the trigger price) vs omitting the key. This ensures `trigger_price: 0` is forwarded to the broker correctly during SL-to-market conversions. Order type is normalized via `.to_s` before `ORDER_TYPE_MAP` lookup, so both symbol and string values resolve correctly.

---

## Background Jobs

All order jobs run on the `order_processing` Sidekiq queue.

| Job | Queue | Retry | Lock | Description |
|-----|-------|-------|------|-------------|
| `Orders::BaseExecutionJob` | order_processing | — | none | Abstract base for Entry/ExitExecutionJob. Validates OAuth token (live only), calls `order_creator`, dispatches to `PlaceService` (live) or `Simulation::FillService` (simulation). Subclasses implement `order_creator`. |
| `Orders::EntryExecutionJob` | order_processing | default | none | Creates and places entry orders (inherits `BaseExecutionJob`) |
| `Orders::ExitExecutionJob` | order_processing | default | none | Creates and places exit orders (inherits `BaseExecutionJob`) |
| `Orders::AdjustExitQuantityJob` | order_processing | 3 | none | Creates SL order if none exists; adjusts SL quantity as entry fills arrive; seeds trailing HWM in Redis if trailing SL is active; reschedules itself (2s delay, max 20 retries) if SL is in `placed` state |
| `Orders::PlaceResidualExitJob` | order_processing | 3 | none | Fires when a live SL exit completes with fewer fills than the entry. Calculates residual quantity (`entry.filled_quantity - sl.filled_quantity`) and places a market exit order for the remainder. No-op if SL covered the full entry. |
| `Orders::WriteLogJob` | order_processing | 3 | none | Atomically upserts an `OrderLog` document in MongoDB with a structured event record (event_type, source, message, status, data, error). Uses `$setOnInsert` + `$push` to avoid race conditions. Live orders only — enqueued by `Orders::OrderLogger`. |
| `Orders::ProcessPostbackJob` | order_processing | 3 | none | Processes broker postback data |
| `Orders::SyncTradesJob` | order_processing | 3 | none | Syncs trade records from broker |
| `Orders::CancelParentEntryJob` | order_processing | 3 | none | Cancels parent entry order when exit completes (partially filled entries); no-op for simulation orders |
| `Orders::CancelOrphanedSlJob` | order_processing | 3 | none | Cancels SL orders that have become orphaned (entry order cancelled with partial fills and no position to protect) |
| `Orders::TrailingStopLossJob` | order_processing | default | until_executed (global) | Trails SL trigger prices as LTP makes new highs/lows for both live and simulation (cron) |
| `Orders::SyncFromBrokerJob` | order_processing | default | until_executed (global) | Polls broker for all active orders (cron) |
| `Orders::Simulation::CheckSlTriggersJob` | order_processing | default | until_executed (global) | Simulation-only: checks LTP against SL trigger prices and fills SL orders locally (cron) |
| `Orders::SyncChargesJob` | order_processing | default | until_executed (global) | Fetches brokerage and statutory charges for all completed today's orders from broker API; persists as `Orders::Charge` records (cron) |

**Cron schedule** (from `config/schedule.yml`):
- `TrailingStopLossJob`: every minute, 09:00-15:00 IST — moves SL trigger as price moves favourably
- `SyncFromBrokerJob`: every minute, 09:00-15:30 IST — polls broker for missed postbacks
- `Simulation::CheckSlTriggersJob`: every minute, 09:00-15:00 IST — triggers simulation SL orders locally when LTP crosses the trigger price
- `SyncChargesJob`: 15:35 IST weekdays — fetches charges after market close; groups by api_configuration for one API call per broker credential set

---

## Broker Integration (Zerodha)

### Postback Webhook

**Endpoint**: `POST /zerodha/postback/:user_id/:api_config_id`

**Authentication**: SHA-256 checksum verification

```
checksum = SHA256(order_id + order_timestamp + api_secret)
```

**Security measures**:
- `skip_before_action :require_authentication` (public endpoint)
- `skip_before_action :verify_authenticity_token` (no CSRF for API)
- Verifies `ApiConfiguration` exists and is OAuth-authorized
- Timing-safe checksum comparison via `ActiveSupport::SecurityUtils.secure_compare`

**Response**: always returns `{ status: "ok" }` immediately; processing happens asynchronously via `ProcessPostbackJob`.

### API Endpoints Used

| Operation | Zerodha API | Method |
|-----------|-------------|--------|
| Place order | `POST /api/orders/:variety` | `place_order` |
| Modify order | `PUT /api/orders/:variety/:order_id` | `modify_order` |
| Cancel order | `DELETE /api/orders/:variety/:order_id` | `cancel_order` |
| Get order detail | `GET /api/orders/:order_id` | `get_order_detail` |
| Get order trades | `GET /api/orders/:order_id/trades` | `get_order_trades` |
| Quote LTP | `GET /api/quote/ltp` | `quote_ltp` (simulation only) |
| Get order charges | `POST /charges/orders` | `orders_charges` |

### Order Tag Convention

Tags are limited to 20 characters by Zerodha.

| Context | Format | Example |
|---------|--------|---------|
| All orders | `{order.id}` | `147` |

Tags are assigned by `PlaceService` immediately before the broker API call (`assign_tag!`). The tag is persisted to the database via `update_columns` before the API call, ensuring it survives process crashes. Simulation orders do not receive tags (they never reach the broker).

**Reconciliation:** If the broker API returns a failure (e.g., timeout), `PlaceService` uses the tag to search the broker's order list (`find_order_by_tag`). If the order is found at the broker, it is reconciled locally. If not found, one retry is attempted. This prevents "ghost orders" — orders placed at the broker but not recorded locally.

---

## Simulation Mode

When a strategy is in `simulation` status, orders follow a parallel path to live but with no broker API calls at any stage:

1. Entry/exit order records are created in the database (same as live)
2. Instead of calling the broker, `Simulation::FillService` fills them immediately: `status: completed`, `average_price = LTP`
3. Stop-loss orders **are** created (gated by `strategy.stop_loss_active?`, which includes simulation)
4. SL orders are set to `trigger_pending` directly — `PlaceService` is never called
5. `Simulation::CheckSlTriggersJob` (cron, every minute) monitors `trigger_pending` SL orders and fills them locally when LTP crosses the trigger price
6. Trailing SL also works for simulation — `TrailingStopLossJob` updates `trigger_price` locally via `sl_order.update!` instead of `ModifyService`
7. No broker communication occurs at any point — no postbacks, no trade syncing

**LTP resolution order (simulation fills)**: Redis cache (`ltp:{instrument_id}`) → Zerodha Quote LTP API fallback

**SL trigger evaluation**: LTP read from Redis (`ltp:{instrument_id}`). Long positions trigger when `ltp <= trigger_price`; short positions when `ltp >= trigger_price`. If LTP is missing from Redis, the SL is skipped that cycle.

---

## Stop-Loss Mechanism

### Lifecycle

```
Entry order fills (filled_quantity or status changes)
  │
  ├── after_commit: schedule_sl_adjustment_if_filled
  │   └── guard: entry_order? && filled_quantity > 0 && strategy.stop_loss_active?
  │
  └── AdjustExitQuantityJob
      ├── guard: no completed exit exists for this instrument
      │
      ├── no active SL → create_and_place_sl
      │   ├── StopLossOrderCreator
      │   │   ├── calculate sl_level from avg_price ± stop_loss_percentage (tick-rounded)
      │   │   ├── set price/trigger based on strategy.exit_order_type (market/limit/sl_m/sl)
      │   │   └── create SL order (stop_loss: true, parent_order: entry_order)
      │   │
      │   ├── Live: PlaceService.call(sl_order)
      │   │   ├── success: order is TRIGGER PENDING (sl_m/sl) or OPEN (limit) on exchange
      │   │   └── failure: order stays "pending" in DB
      │   │                → recovered by ScanExitRuleJob.recover_pending_sl_orders
      │   └── Simulation: sl_order.update!(status: "trigger_pending")
      │       → monitored by Simulation::CheckSlTriggersJob
      │
      └── active SL exists → adjust_sl_quantity to match entry filled_quantity
```

### SL-to-Market Conversion

When exit rules match an instrument that already has an active SL order, the system converts the SL order to a market order rather than creating a second exit. The conversion also atomically resizes the SL order to `entry_order.filled_quantity` if the quantity has drifted (e.g., due to partial fills).

```
ExitOrderCreator detects active SL order
  ├── Live → ConvertToMarketService(quantity: entry_order.filled_quantity)
  │   ├── cancel parent entry if still active
  │   ├── if on exchange: modify order at broker
  │   │   (order_type → MARKET, trigger_price: 0[, quantity if changed])
  │   └── update local: order_type: :market, trigger_price: nil[, quantity if changed]
  │       (stop_loss flag is NOT cleared — order retains its SL identity)
  │
  └── Simulation → fill SL locally (no broker call)
      ├── LTP read from Redis (ltp:{instrument_id}); falls back to entry avg_price if missing
      └── sl_order.update!(status: "completed", order_type: :market,
                           average_price: ltp, filled_quantity: entry.filled_quantity)
```

### Recovery

If `AdjustExitQuantityJob` fails to place the SL order (broker rejection, network error), the order remains `pending` in the database. On each run, `ScanExitRuleJob` calls `recover_pending_sl_orders` which retries `PlaceService.call` on all pending SL orders for that execution (live only — simulation SL orders are created with `trigger_pending` status directly and never enter `pending`, so recovery is a no-op for simulation).

---

## Trailing Stop-Loss

An optional add-on to the fixed stop-loss that moves the SL trigger as price moves favourably, locking in profits. It never moves against the position.

### Configuration (Strategy)

| Field | Type | Description |
|-------|------|-------------|
| `trailing_sl_enabled` | boolean | Enables trailing (requires `stop_loss_enabled: true`) |
| `trail_percentage` | decimal (5,2) | Distance kept between the high-water mark and the SL level (0.5-5.0%) |
| `trail_step_percentage` | decimal (5,2), nullable | Minimum HWM improvement (%) required before updating the SL (0.1-5.0%). Optional — when nil, every HWM improvement triggers an update |

All three fields are set on the strategy form. `trailing_sl_active?` returns true when `active_mode? && stop_loss_enabled? && trailing_sl_enabled?` — i.e., for both live and simulation strategies.

### High-Water Mark (HWM)

The trailing SL is anchored to the best price seen since entry:

- **Long**: HWM = highest LTP since entry. SL = `HWM × (1 − trail_pct / 100)`.
- **Short**: HWM = lowest LTP since entry. SL = `HWM × (1 + trail_pct / 100)`.

The HWM is stored in Redis (not the database — it is ephemeral intraday data):

```
Key:  trailing_sl:hwm:{order_id}
TTL:  8 hours
Unit: float string (e.g. "205.5")
```

**Seeding**: When a new SL order is placed by `AdjustExitQuantityJob`, if `strategy.trailing_sl_active?` is true, the HWM is initialised to `entry_order.average_price`. This ensures the SL starts trailing from the fill price immediately.

**Recovery**: If Redis restarts or the key expires, the job re-seeds from `entry_order.average_price` on the next run. The SL will not move backward — the re-seeded level will only ever be ≤ the last trailed level for longs (≥ for shorts), so the recovery is conservative but safe.

### TrailingStopLossJob

Runs every minute (09:00-15:00 IST). Single global instance (`until_executed` lock with empty lock args).

**Algorithm per run:**

```
1. Query active SL orders (status: open | trigger_pending, stop_loss: true)
   joined to strategies (live OR simulation, trailing_sl_enabled: true, stop_loss_enabled: true)

2. Batch-fetch LTPs:  mget ltp:{instrument_id} for all instruments
3. Batch-fetch HWMs:  mget trailing_sl:hwm:{order_id} for all SL orders

4. For each SL order:
   a. Skip if no LTP in Redis
   b. Seed HWM from entry_order.average_price if key missing
   c. Update HWM: max(hwm, ltp) for long | min(hwm, ltp) for short
   d. If trail_step_percentage set: skip if |new_hwm − hwm| / hwm × 100 < trail_step_percentage
      (throttle — HWM NOT persisted; retry next minute)
   e. Compute new_trigger = hwm × (1 ± trail_pct / 100), rounded to tick
   f. Skip if new_trigger does not improve on current trigger_price
      (long: new_trigger must be > current; short: must be < current)
   g. Live:       ModifyService.call(order, {trigger_price: new_trigger [, price: sl_limit]})
      Simulation: sl_order.update!(trigger_price: new_trigger [, price: sl_limit])
   h. Persist updated HWM back to Redis (reset TTL to 8h)
   i. Send Telegram notification on success
   j. On ModifyService::ModificationError (live): log + Sentry, continue to next order
```

The tick-rounding delegates to `Orders::StopLoss::PriceCalculator` (same module used by `StopLossOrderCreator`).

### Edge Cases

| Scenario | Behaviour |
|----------|-----------|
| Exit rule fires mid-trail | `ConvertToMarketService` converts SL to market; trailing job skips completed/non-modifiable orders |
| Quantity adjustment during trail | Different fields modified (quantity vs trigger_price); if a concurrent API conflict occurs, trailing retries next minute |
| Strategy deactivated mid-trail | Query filters `status: [:live, :simulation]`; SL stays at last trailed level (on exchange for live, in DB for simulation) |
| Redis restart / HWM lost | Re-seeds from `entry_order.average_price`; SL never moves backward |
| SL in `placed` status | Not included in query (only `open`/`trigger_pending`); retried next minute |
| `exit_order_type: :sl` | Both `trigger_price` and `price` (limit leg) are updated in a single modify call |

---

## Status Synchronization

Orders are kept in sync with the broker through two independent channels:

### 1. Real-Time Postbacks (Primary)

Zerodha pushes order status changes to the postback URL. The `PostbackHandler` updates the order and triggers downstream actions (trade sync, SL creation, notifications).

### 2. Polling Fallback (Safety Net)

`SyncFromBrokerJob` runs every minute during market hours. It fetches the latest status for all active orders with a `broker_order_id` and updates any that have changed. This catches cases where postbacks are delayed or lost.

Both paths produce identical outcomes — same status updates, same trade sync triggers, same notifications.

---

## Notifications

Order events generate Telegram notifications (when strategy is `live` or `simulation` and user has Telegram enabled):

| Event | Message Format |
|-------|----------------|
| Order placed | `Order placed: BUY 10 RELIANCE @ MARKET` |
| Order rejected (on placement) | `Order rejected: BUY 10 RELIANCE. Reason: ...` |
| Order completed (postback) | `Order COMPLETED: BUY 10/10 RELIANCE @ avg 2500.0` |
| Order rejected (postback) | `Order REJECTED: BUY 10 RELIANCE. Reason: ...` |
| Order cancelled (postback) | `Order CANCELLED: BUY 10 RELIANCE. Filled: 5/10` |
| Order open (postback) | `Order OPEN: BUY 10 RELIANCE is now live on exchange` |
| Cancellation requested | `Order cancellation requested: BUY 10 RELIANCE` |
| SL trailed | `Trailing SL moved up for RELIANCE: 196.0 → 202.9` |
| SL quantity adjustment failed | `SL quantity adjustment failed for RELIANCE (...). Please verify your position.` |
| Simulation SL triggered | `Simulation SL triggered for RELIANCE at 195.0 (trigger: 196.0)` |

Notifications are **not** sent in draft mode. Simulation mode sends notifications for SL trigger events (via `CheckSlTriggersJob`) and SL trail moves (via `TrailingStopLossJob`).

---

## Idempotency and Safety

### Database-Level Duplicate Prevention

Unique index on `(strategies_execution_id, instrument_id, transaction_type)` WHERE `strategies_execution_id IS NOT NULL AND status NOT IN ('cancelled', 'rejected')` prevents duplicate active orders even under race conditions. Cancelled or rejected orders are excluded from the constraint, allowing re-creation.

### Application-Level Patterns

- `Order.not_failed.find_or_create_by` + check `previously_new_record?` — only returns newly created orders; scoped to exclude cancelled/rejected orders so new orders can be created after failures
- `rescue ActiveRecord::RecordNotUnique` — gracefully handles concurrent creation attempts
- Pessimistic locking on `Strategies::Execution` — serializes order creation within an execution
- `PlaceService` validates `broker_order_id.blank?` — prevents double placement
- `SyncTradesService` uses `find_by(reference_number)` — no duplicate trade records

### Daily Entry Cap

`EntryOrderCreator` counts today's entry orders inside the execution lock and limits new orders to `strategy.daily_max_entry - existing_count`. Default cap: 5.

---

## Edge Cases and Gaps

The following items are areas where the current implementation may need attention. Some are conscious choices to defer, others are potential gaps to consider.

### Currently Not Handled

1. **Intraday auto square-off — open position**: If an entry order is already completed (position is open) and Zerodha places a new market sell at 3:20 PM to square off the position, the system has no knowledge of that broker-placed order. Any active SL orders remain on the exchange and could execute after the position is already closed, creating an unintended short. No clean solution without position-level tracking (Zerodha positions API), which is not currently implemented.

2. **Short selling constraints**: The system supports `position_type: :short`, but intraday short selling on equity (MIS) has delivery risk if not squared off. When `delivery` product type is activated, short selling semantics will differ (no short selling allowed with CNC for equity).

3. **Token expiry mid-session**: If the Zerodha access token expires during the trading day, new entry/exit orders cannot be placed. Active SL orders already on the exchange are unaffected. There is no automatic re-authentication.

### Broker-Specific Considerations (Zerodha / Kite Connect v3)

4. **Market protection**: Zerodha's MARKET and SL-M orders support a `market_protection` parameter (percentage or auto) to limit slippage. This is not currently exposed in the adapter.

5. **Cover Orders and Iceberg Orders**: Zerodha supports `co` (cover orders with built-in SL) and `iceberg` (split large orders). Neither variety is implemented. Cover orders could simplify the SL flow for strategies that always want SL protection.

6. **Rate limits**: Zerodha enforces API rate limits (10 requests/second for order APIs). The system does not implement rate limiting or request queuing. High-frequency strategies with many instruments could hit limits.

7. **Order history retention**: Zerodha order history is available only for the current trading day. Historical order data is retained in the local database but not re-synced after the trading day.

8. **Freeze quantity**: Exchanges impose maximum order quantity limits (freeze quantity). Orders exceeding this limit are rejected. The system does not validate quantity against freeze limits before placement.

9. **Circuit limits**: Exchange-imposed price bands can cause LIMIT and SL orders to be rejected if the price falls outside circuit limits. No pre-validation is performed.

---

## Specs

| Area | File |
|------|------|
| Order model | `spec/models/order_spec.rb` |
| Charge model | `spec/models/orders/charge_spec.rb` |
| Trade model | `spec/models/trade_spec.rb` |
| StatusHistory model | `spec/models/orders/status_history_spec.rb` |
| PlaceService | `spec/services/orders/place_service_spec.rb` |
| CancelService | `spec/services/orders/cancel_service_spec.rb` |
| ModifyService | `spec/services/orders/modify_service_spec.rb` |
| EntryOrderCreator | `spec/services/orders/entry_order_creator_spec.rb` |
| ExitOrderCreator | `spec/services/orders/exit_order_creator_spec.rb` |
| StopLossOrderCreator | `spec/services/orders/stop_loss_order_creator_spec.rb` |
| StopLoss::PriceCalculator | `spec/services/orders/stop_loss/price_calculator_spec.rb` |
| ConvertToMarketService | `spec/services/orders/stop_loss/convert_to_market_service_spec.rb` |
| PostbackHandler | `spec/services/orders/postback_handler_spec.rb` |
| StatusMapper | `spec/services/orders/status_mapper_spec.rb` |
| SyncTradesService | `spec/services/orders/sync_trades_service_spec.rb` |
| SyncFromBrokerService | `spec/services/orders/sync_from_broker_service_spec.rb` |
| Simulation::FillService | `spec/services/orders/simulation/fill_service_spec.rb` |
| ZerodhaAdapter | `spec/services/orders/adapters/zerodha_adapter_spec.rb` |
| AdjustExitQuantityJob | `spec/sidekiq/orders/adjust_exit_quantity_job_spec.rb` |
| PlaceResidualExitJob | `spec/sidekiq/orders/place_residual_exit_job_spec.rb` |
| TrailingStopLossJob | `spec/sidekiq/orders/trailing_stop_loss_job_spec.rb` |
| EntryExecutionJob | `spec/sidekiq/orders/entry_execution_job_spec.rb` |
| ExitExecutionJob | `spec/sidekiq/orders/exit_execution_job_spec.rb` |
| ProcessPostbackJob | `spec/sidekiq/orders/process_postback_job_spec.rb` |
| SyncTradesJob | `spec/sidekiq/orders/sync_trades_job_spec.rb` |
| CancelParentEntryJob | `spec/sidekiq/orders/cancel_parent_entry_job_spec.rb` |
| CancelOrphanedSlJob | `spec/sidekiq/orders/cancel_orphaned_sl_job_spec.rb` |
| Simulation::CheckSlTriggersJob | `spec/sidekiq/orders/simulation/check_sl_triggers_job_spec.rb` |
| SyncFromBrokerJob | `spec/sidekiq/orders/sync_from_broker_job_spec.rb` |
| SyncChargesJob | `spec/sidekiq/orders/sync_charges_job_spec.rb` |
| PostbackController | `spec/requests/zerodha/postback_controller_spec.rb` |

---

## Related Modules

- [Strategies](strategies.md) — triggers order creation via scan jobs
- [Rule Engine](rule_engine.md) — evaluates entry/exit rules that drive order signals
- [Notifications](notifications.md) — delivers order event alerts via Telegram
- [Real-Time Data Pipeline](realtime_data_pipeline.md) — provides LTP data for simulation fills
