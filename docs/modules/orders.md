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
10. [Status Synchronization](#status-synchronization)
11. [Notifications](#notifications)
12. [Idempotency and Safety](#idempotency-and-safety)
13. [Edge Cases and Gaps](#edge-cases-and-gaps)
14. [Specs](#specs)
15. [Related Modules](#related-modules)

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
      ├── after_commit callback #2: schedule_stop_loss_if_entry_completed
      │   └── enqueues CreateStopLossJob(order.id) ← (if entry + completed + live + SL enabled)
      │
      ├── enqueues SyncTradesJob(order.id) ← (filled_quantity increased)
      │
      └── creates OrderNotification: "Order COMPLETED: BUY 10/10 RELIANCE @ avg 2500.0"
```

### Phase 5: Stop-Loss Order Auto-Created

```
CreateStopLossJob
  │
  ├── checks: entry_order? && completed? && strategy.live? && stop_loss_enabled?
  ├── checks: no active exit order already exists for this instrument+execution
  │
  ├── StopLossOrderCreator.call(entry_order)
  │   ├── sl_level = avg_price × (1 − stop_loss_pct / 100)  [long]
  │   │            = avg_price × (1 + stop_loss_pct / 100)  [short]
  │   ├── rounds sl_level to tick size (floor for long, ceil for short)
  │   ├── sets price/trigger based on strategy.exit_order_type (market/limit/sl_m/sl)
  │   └── Order.find_or_create_by(execution, instrument, exit_txn_type, stop_loss: true)
  │       quantity: filled_quantity
  │
  └── PlaceService.call(sl_order)
      └── on failure: logs + Sentry, does NOT re-raise
          (pending SL order stays in DB for retry by ScanExitRuleJob)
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

---

## Models

### Order (`app/models/order.rb`)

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

**After-Commit Callbacks** (on update, when status changes):
1. `record_status_change` — creates `Orders::StatusHistory` with from/to status, timestamp
2. `schedule_sl_adjustment_if_filled` — if entry order has fills on a live strategy with SL enabled, enqueues `AdjustExitQuantityJob`
3. `cancel_parent_entry_if_exit_completed` — if exit order just completed on a live strategy and parent entry is still active, enqueues `CancelParentEntryJob` to cancel the remaining pending quantity on the entry order

**Key Methods**:
- `entry_order?` — `parent_order_id.nil?`
- `exit_order?` — `parent_order_id.present?`
- `fully_filled?` / `partially_filled?` — compare filled_quantity vs quantity
- `paired_order` — returns parent or first child (the other side of the trade)
- `realized_pnl` — `(sell_avg - buy_avg) × min(buy_filled, sell_filled)`

**Unique Constraint**: `(strategies_execution_id, instrument_id, transaction_type)` WHERE `strategies_execution_id IS NOT NULL` — prevents duplicate orders at the database level.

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

Creates entry orders for matched instruments.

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

Creates rule-based exit orders or converts existing SL orders when exit rules fire.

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
  | `limit` | `price = ltp × 0.999` | `price = ltp × 1.001` |
  | `sl_m` | `trigger = ltp × 0.999` | `trigger = ltp × 1.001` |
  | `sl` | `trigger = ltp × 0.999`; `price = trigger × 0.995` | `trigger = ltp × 1.001`; `price = trigger × 1.005` |

  All values rounded to 2 decimal places (no tick-size rounding on rule exits).

- `product_type`, `user`, and `api_configuration` are copied from the entry order
- Uses `find_or_create_by` for idempotency

### Orders::StopLossOrderCreator (`app/services/orders/stop_loss_order_creator.rb`)

Creates a stop-loss exit order after an entry order completes.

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

### Orders::Simulation::FillService (`app/services/orders/simulation/fill_service.rb`)

Instantly fills orders in simulation mode using LTP prices.

**Price source**: Redis (`ltp:{instrument_id}`) with fallback to Zerodha Quote LTP API.

**Behavior**: marks all orders as `completed` with `average_price = LTP`, `filled_quantity = quantity`. After-commit callbacks fire but stop-loss creation is gated behind `strategy.live?`, so no SL orders are placed in simulation.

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
| `Orders::EntryExecutionJob` | order_processing | default | none | Creates and places entry orders |
| `Orders::ExitExecutionJob` | order_processing | default | none | Creates and places exit orders |
| `Orders::CreateStopLossJob` | order_processing | **false** | none | Creates and places SL order after entry fill |
| `Orders::ProcessPostbackJob` | order_processing | 3 | none | Processes broker postback data |
| `Orders::SyncTradesJob` | order_processing | 3 | none | Syncs trade records from broker |
| `Orders::AdjustExitQuantityJob` | order_processing | 3 | none | Adjusts SL order quantity as entry fills arrive; reschedules itself (2s delay, max 20 retries) if SL is in `placed` state |
| `Orders::CancelParentEntryJob` | order_processing | 3 | none | Cancels parent entry order when exit completes (partially filled entries) |
| `Orders::SyncFromBrokerJob` | order_processing | default | until_executed (global) | Polls broker for all active orders (cron) |

**Cron schedule** (from `config/schedule.yml`):
- `SyncFromBrokerJob`: every minute, 09:00–15:30 IST — polls broker for missed postbacks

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

### Order Tag Convention

Tags are limited to 20 characters by Zerodha.

| Context | Format | Example |
|---------|--------|---------|
| All orders | `{order.id}` | `147` |

Tags are assigned by `PlaceService` immediately before the broker API call (`assign_tag!`). The tag is persisted to the database via `update_columns` before the API call, ensuring it survives process crashes. Simulation orders do not receive tags (they never reach the broker).

**Reconciliation:** If the broker API returns a failure (e.g., timeout), `PlaceService` uses the tag to search the broker's order list (`find_order_by_tag`). If the order is found at the broker, it is reconciled locally. If not found, one retry is attempted. This prevents "ghost orders" — orders placed at the broker but not recorded locally.

---

## Simulation Mode

When a strategy is in `simulation` status, orders follow a simplified path:

1. Order records are created in the database (same as live)
2. Instead of calling the broker, `Simulation::FillService` is invoked
3. All orders are immediately marked `completed` with `average_price = LTP`
4. Stop-loss orders are **not** created (gated by `strategy.live?`)
5. No broker communication occurs — no postbacks, no trade syncing

**LTP resolution order**: Redis cache (`ltp:{instrument_id}`) → Zerodha Quote LTP API fallback

---

## Stop-Loss Mechanism

### Lifecycle

```
Entry order completes
  │
  ├── after_commit: schedule_stop_loss_if_entry_completed
  │   └── guard: entry_order? && completed? && strategy.live? && stop_loss_enabled?
  │
  └── CreateStopLossJob
      ├── guard: no active exit order already exists
      │
      ├── StopLossOrderCreator
      │   ├── calculate sl_level from avg_price ± stop_loss_percentage (tick-rounded)
      │   ├── set price/trigger based on strategy.exit_order_type (market/limit/sl_m/sl)
      │   └── create SL order (stop_loss: true, parent_order: entry_order)
      │
      └── PlaceService.call(sl_order)
          ├── success: order is TRIGGER PENDING (sl_m/sl) or OPEN (limit) on exchange
          └── failure: order stays "pending" in DB
                       → recovered by ScanExitRuleJob.recover_pending_sl_orders
```

### SL-to-Market Conversion

When exit rules match an instrument that already has an active SL order, the system converts the SL order to a market order rather than creating a second exit. The conversion also atomically resizes the SL order to `entry_order.filled_quantity` if the quantity has drifted (e.g., due to partial fills).

```
ExitOrderCreator detects active SL order
  └── ConvertToMarketService(quantity: entry_order.filled_quantity)
      ├── if on exchange: modify order at broker
      │   (order_type → MARKET, trigger_price: 0[, quantity if changed])
      └── update local: order_type: :market, trigger_price: nil[, quantity if changed]
          (stop_loss flag is NOT cleared — order retains its SL identity)
```

### Recovery

If `CreateStopLossJob` fails to place the SL order (broker rejection, network error), the order remains `pending` in the database. On each run, `ScanExitRuleJob` calls `recover_pending_sl_orders` which retries `PlaceService.call` on all pending SL orders for that execution.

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

Order events generate Telegram notifications (when strategy is `live` and user has Telegram enabled):

| Event | Message Format |
|-------|----------------|
| Order placed | `Order placed: BUY 10 RELIANCE @ MARKET` |
| Order rejected (on placement) | `Order rejected: BUY 10 RELIANCE. Reason: ...` |
| Order completed (postback) | `Order COMPLETED: BUY 10/10 RELIANCE @ avg 2500.0` |
| Order rejected (postback) | `Order REJECTED: BUY 10 RELIANCE. Reason: ...` |
| Order cancelled (postback) | `Order CANCELLED: BUY 10 RELIANCE. Filled: 5/10` |
| Order open (postback) | `Order OPEN: BUY 10 RELIANCE is now live on exchange` |
| Cancellation requested | `Order cancellation requested: BUY 10 RELIANCE` |

Notifications are **not** sent in simulation mode or draft mode.

---

## Idempotency and Safety

### Database-Level Duplicate Prevention

Unique index on `(strategies_execution_id, instrument_id, transaction_type)` WHERE `strategies_execution_id IS NOT NULL` prevents duplicate orders even under race conditions.

### Application-Level Patterns

- `Order.find_or_create_by` + check `previously_new_record?` — only returns newly created orders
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

1. **Partial fills**: The system reacts to every fill increment. The `Order` model's `after_commit` callback fires whenever `filled_quantity` increases (via `saved_change_to_filled_quantity?`), enqueuing `AdjustExitQuantityJob`. The job is the single source of truth for SL lifecycle: if no active SL order (`stop_loss: true`) exists it creates one (via `StopLossOrderCreator`) with `quantity: filled_quantity`; if one already exists it adjusts its quantity to match the current `filled_quantity` — updating the record directly for `pending` SL orders, calling `ModifyService` for `open`/`trigger_pending` ones. When the SL order is in the transient `placed` state (broker-acknowledged but not yet exchange-confirmed), the job reschedules itself via `perform_in(2.seconds, entry_order_id, retry_count + 1)` rather than skipping, because the fill that triggered the job may be the final one (COMPLETE) with no further postback coming. Retries are capped at `MAX_PLACED_RETRIES = 20` (≈40s total); after that, the job logs an error and stops. Remaining gaps:
   - If the SL order is already `trigger_pending` or `open` when a further fill arrives, `ModifyService` calls the broker to adjust quantity. If that modification is rejected (e.g., the SL triggered simultaneously), the error is caught and logged as a warning — the SL executes at its original quantity.
   - A partially filled entry that is subsequently cancelled retains a correctly sized SL order targeting `filled_quantity`, but there is no automated workflow to cancel that SL or notify the user that the position is now effectively closed by cancellation rather than by a rule-driven exit.

2. **Intraday auto square-off**: MIS orders are auto-squared off by Zerodha around 3:20 PM. The system receives the cancellation postback, but:
   - There is no explicit handling for broker-initiated square-off vs user-initiated cancellation
   - If an entry order is partially filled and squared off, the SL order (if any) remains on the exchange targeting the original quantity

3. **Short selling constraints**: The system supports `position_type: :short`, but intraday short selling on equity (MIS) has delivery risk if not squared off. When `delivery` product type is activated, short selling semantics will differ (no short selling allowed with CNC for equity).

6. **Token expiry mid-session**: If the Zerodha access token expires during the trading day (tokens last one day), all pending order operations will fail. The system logs a warning and skips, but:
   - Active SL orders on the exchange are unaffected (they are already placed)
   - New entry/exit orders cannot be placed until re-authentication
   - There is no automatic re-authentication or user alert specifically for token expiry

7. **Multiple exit orders per entry**: The unique constraint is on `(execution, instrument, transaction_type)`. If both a regular exit order and a SL exit order exist for the same instrument, they share the same `transaction_type` (sell for long). The SL order has `stop_loss: true` to differentiate. However, the unique constraint only allows one non-SL exit order per instrument per execution. If a regular exit is cancelled and a new one needs to be created, `find_or_create_by` will find the cancelled one instead of creating a new one.

8. **Order modification not used in automated flow**: `ModifyService` exists but is not called by any automated job or service. It is available for manual/UI-driven modifications only.

9. **SL order quantity uses `filled_quantity`**: The SL order is created with `quantity: entry_order.filled_quantity`. If the entry order was partially filled, this is correct. But if additional fills arrive after the SL order is created, the SL quantity will be stale.

10. **Race between exit rule and SL trigger**: If the SL order triggers on the exchange at nearly the same time as the exit rule matches, the `ConvertToMarketService` may attempt to modify an order that has already been executed. The broker will reject the modification, and the `rescue` in `ExitOrderCreator` will swallow the error.

### Broker-Specific Considerations (Zerodha / Kite Connect v3)

11. **Market protection**: Zerodha's MARKET and SL-M orders support a `market_protection` parameter (percentage or auto) to limit slippage. This is not currently exposed in the adapter.

12. **Cover Orders and Iceberg Orders**: Zerodha supports `co` (cover orders with built-in SL) and `iceberg` (split large orders). Neither variety is implemented. Cover orders could simplify the SL flow for strategies that always want SL protection.

13. **Rate limits**: Zerodha enforces API rate limits (10 requests/second for order APIs). The system does not implement rate limiting or request queuing. High-frequency strategies with many instruments could hit limits.

14. **Order history retention**: Zerodha order history is available only for the current trading day. Historical order data is retained in the local database but not re-synced after the trading day.

15. **Freeze quantity**: Exchanges impose maximum order quantity limits (freeze quantity). Orders exceeding this limit are rejected. The system does not validate quantity against freeze limits before placement.

16. **Circuit limits**: Exchange-imposed price bands can cause LIMIT and SL orders to be rejected if the price falls outside circuit limits. No pre-validation is performed.

---

## Specs

| Area | File |
|------|------|
| Order model | `spec/models/order_spec.rb` |
| Trade model | `spec/models/trade_spec.rb` |
| StatusHistory model | `spec/models/orders/status_history_spec.rb` |
| PlaceService | `spec/services/orders/place_service_spec.rb` |
| CancelService | `spec/services/orders/cancel_service_spec.rb` |
| ModifyService | `spec/services/orders/modify_service_spec.rb` |
| EntryOrderCreator | `spec/services/orders/entry_order_creator_spec.rb` |
| ExitOrderCreator | `spec/services/orders/exit_order_creator_spec.rb` |
| StopLossOrderCreator | `spec/services/orders/stop_loss_order_creator_spec.rb` |
| ConvertToMarketService | `spec/services/orders/stop_loss/convert_to_market_service_spec.rb` |
| PostbackHandler | `spec/services/orders/postback_handler_spec.rb` |
| StatusMapper | `spec/services/orders/status_mapper_spec.rb` |
| SyncTradesService | `spec/services/orders/sync_trades_service_spec.rb` |
| SyncFromBrokerService | `spec/services/orders/sync_from_broker_service_spec.rb` |
| Simulation::FillService | `spec/services/orders/simulation/fill_service_spec.rb` |
| ZerodhaAdapter | `spec/services/orders/adapters/zerodha_adapter_spec.rb` |
| AdjustExitQuantityJob | `spec/sidekiq/orders/adjust_exit_quantity_job_spec.rb` |
| EntryExecutionJob | `spec/sidekiq/orders/entry_execution_job_spec.rb` |
| ExitExecutionJob | `spec/sidekiq/orders/exit_execution_job_spec.rb` |
| CreateStopLossJob | `spec/sidekiq/orders/create_stop_loss_job_spec.rb` |
| ProcessPostbackJob | `spec/sidekiq/orders/process_postback_job_spec.rb` |
| SyncTradesJob | `spec/sidekiq/orders/sync_trades_job_spec.rb` |
| CancelParentEntryJob | `spec/sidekiq/orders/cancel_parent_entry_job_spec.rb` |
| SyncFromBrokerJob | `spec/sidekiq/orders/sync_from_broker_job_spec.rb` |
| PostbackController | `spec/requests/zerodha/postback_controller_spec.rb` |

---

## Related Modules

- [Strategies](strategies.md) — triggers order creation via scan jobs
- [Rule Engine](rule_engine.md) — evaluates entry/exit rules that drive order signals
- [Notifications](notifications.md) — delivers order event alerts via Telegram
- [Real-Time Data Pipeline](realtime_data_pipeline.md) — provides LTP data for simulation fills
