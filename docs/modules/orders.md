# Orders Module

Order creation, placement, tracking, and trade synchronization with broker APIs. Uses adapter pattern for broker abstraction and idempotency patterns for safe concurrent execution.

**Status**: WIP on branch `i#60`

## Models

### Order (`app/models/order.rb`)

**Enums**:
- `transaction_type`: buy: 1, sell: 2 (prefix: true)
- `order_type`: market: 1, limit: 2 (sl: 3, sl_m: 4 COMMENTED OUT — not active)
- `product_type`: intraday: 1 (delivery: 2 COMMENTED OUT — not active)
- `validity`: day: 1 (ioc: 2, ttl: 3 COMMENTED OUT — not active)
- `exchange`: nse: 1, bse: 2 (prefix: true)

**Associations**:
- `belongs_to :user`
- `belongs_to :instrument`
- `belongs_to :api_configuration`
- `belongs_to :strategy, optional: true`
- `belongs_to :strategies_execution, optional: true` (class: `Strategies::Execution`)
- `belongs_to :rule_executions_instrument, optional: true`
- `belongs_to :parent_order, optional: true, class_name: "Order"`
- `has_many :child_orders` (class: Order, fk: parent_order_id)
- `has_many :status_histories` (class: `Orders::StatusHistory`)
- `has_many :trades`
- `has_many :order_notifications`

**Key Fields**:
- Core: user_id, instrument_id, api_configuration_id, strategy_id, strategies_execution_id, rule_executions_instrument_id
- Params: transaction_type, order_type, product_type, quantity, price, trigger_price, validity, disclosed_quantity, tag (max 20 chars)
- Status: status (string, default: "pending"), status_message, status_changed_at
- Broker: broker_order_id, exchange_order_id, exchange
- Execution: filled_quantity, pending_quantity, cancelled_quantity, average_price
- JSON: broker_params, broker_response, metadata (all jsonb, default: {})
- Timestamps: placed_at, exchange_timestamp, last_updated_at

**Status Lifecycle**:
```
pending → placed → open → completed
                       → cancelled
                 → completed
                 → rejected
         → rejected
pending → placed → trigger_pending → open → completed/cancelled
```

**Scopes**: `.active` (pending/placed/open/trigger_pending), `.completed`, `.failed` (rejected/cancelled), `.for_strategy(id)`, `.today`

**Entry/Exit Linking**:
- Exit orders have `parent_order_id` set to the corresponding entry order (looked up by execution + instrument + entry_transaction_type)
- Entry orders have `parent_order_id = nil`
- `paired_order`: returns the linked order from either side (parent_order for exits, first child_order for entries)
- `entry_order?` / `exit_order?`: predicates based on `parent_order_id`
- `realized_pnl`: calculates `(sell_price - buy_price) * min(buy_filled, sell_filled)`. Returns `nil` if pair incomplete or prices unavailable. Works from either the entry or exit order.

**Predicates**: `fully_filled?`, `partially_filled?`, `entry_order?`, `exit_order?`

**Callbacks**: `after_commit :record_status_change, on: :update, if: :saved_change_to_status?` — creates StatusHistory

**Validations**: presence of transaction_type, order_type, product_type, quantity, exchange, validity; quantity > 0; price required if limit order; tag max 20 chars

**Unique Index** (idempotency): `[strategies_execution_id, instrument_id, transaction_type]` WHERE strategies_execution_id IS NOT NULL

### Trade (`app/models/trade.rb`)
- `belongs_to :order`
- **Enums**: `transaction_type` (buy: 1, sell: 2)
- **Fields**: reference_number, exchange_reference_number, quantity, price, transaction_type, traded_at, broker_data (jsonb)
- **Validations**: quantity, price, transaction_type, traded_at presence; quantity, price > 0
- **Scope**: `.today`

## Services

### PlaceService (`app/services/orders/place_service.rb`)
- **Entry**: `.call(order:)`
- **Error**: `PlacementError < StandardError`
- **Flow**:
  1. Validate: order is pending, not already placed, passes model validations
  2. Validate: API config authorized, token not expired
  3. Resolve adapter (currently "zerodha" only)
  4. Call `adapter.place_order(order)`
  5. Success: update status=placed, set broker_order_id, placed_at; dispatch notification
  6. Failure: update status=rejected; dispatch notification; raise PlacementError

### CancelService (`app/services/orders/cancel_service.rb`)
- **Entry**: `.call(order:)`
- **Cancellable statuses**: placed, open, trigger_pending
- Validates broker_order_id present, API authorized
- Calls `adapter.cancel_order(order)` → updates status=cancelled

### ModifyService (`app/services/orders/modify_service.rb`)
- **Entry**: `.call(order:, params:)`
- **Modifiable statuses**: open, trigger_pending
- Modifiable params: quantity, price, trigger_price, order_type, validity, disclosed_quantity

### SyncTradesService (`app/services/orders/sync_trades_service.rb`)
- **Entry**: `.call(order:)`
- Skips if filled_quantity=0 or no broker_order_id
- Calls `adapter.fetch_trades(order)`
- Uses `find_or_create` by reference_number (idempotent)
- Returns `{ status:, trades_synced:, trades: }`

### PostbackHandler (`app/services/orders/postback_handler.rb`)
- **Entry**: `.call(api_config:, params:)`
- **Flow**:
  1. Find order by broker_order_id + api_configuration_id
  2. Map broker status → app status via StatusMapper
  3. Update order: status, filled/pending/cancelled quantities, average_price
  4. Merge postback params into broker_response (audit trail)
  5. Only set status_changed_at if status actually changed (prevents duplicate history)
  6. If filled_quantity increased: enqueue SyncTradesJob
  7. Dispatch notification based on status
- **Notification messages**:
  - completed: "Order COMPLETED: BUY 10/10 RELIANCE @ avg 100.5"
  - rejected: "Order REJECTED: ... Reason: ..."
  - cancelled: "Order CANCELLED: ... Filled: 5/10"
  - open: "Order OPEN: ... is now live on exchange"

### StatusMapper (`app/services/orders/status_mapper.rb`)
- **Entry**: `.call(broker:, status:)`
- **Zerodha mapping**:

| Zerodha Status | App Status |
|----------------|------------|
| OPEN | open |
| COMPLETE | completed |
| CANCELLED | cancelled |
| REJECTED | rejected |
| TRIGGER PENDING | trigger_pending |
| OPEN PENDING / VALIDATION PENDING / PUT ORDER REQ RECEIVED / AMO REQ RECEIVED | placed |
| MODIFY PENDING / CANCEL PENDING | open |
| Unknown | pending |

## Adapters

### Base (`app/services/orders/adapters/base.rb`)
- Abstract class defining the adapter interface
- Constructor: `initialize(api_configuration)`
- Abstract methods: `place_order`, `modify_order`, `cancel_order`, `fetch_trades`, `build_payload`, `api_client`

### ZerodhaAdapter (`app/services/orders/adapters/zerodha_adapter.rb`)
- **Extends**: `Orders::Adapters::Base`
- **Mappings**:
  - PRODUCT_MAP: intraday→"MIS", delivery→"CNC", normal→"NRML"
  - ORDER_TYPE_MAP: market→"MARKET", limit→"LIMIT", sl→"SL", sl_m→"SL-M"
- **place_order(order)**: builds payload → `api_client.place_order(payload)` → returns `{ success, order_id, raw_response }`
- **cancel_order(order)**: sends variety + broker_order_id
- **modify_order(order, params)**: builds modify payload with updated fields
- **fetch_trades(order)**: `api_client.get_order_trades(broker_order_id)` → normalizes each trade
- **build_payload(order)**: Maps order fields to Zerodha format (tradingsymbol, exchange, transaction_type, etc.), compacts nils
- **normalize_trade(trade_data)**: Maps Zerodha trade fields → app fields (trade_id→reference_number, fill_timestamp→traded_at)
- **api_client**: Lazily initializes `Zerodha::ApiService`

## Background Jobs

### EntryExecutionJob (`app/sidekiq/orders/entry_execution_job.rb`)
- **Parameters**: execution_id, rule_execution_id, instrument_ids
- **Queue**: order_processing
- **Flow**:
  1. Load execution, strategy, api_config
  2. For live mode: verify API authorized + token not expired
  3. Call `EntryOrderCreator` to create orders (with daily-max + lock)
  4. For live mode: place each order via PlaceService
  5. For simulation mode: call `Orders::Simulation::FillService`

### ExitExecutionJob (`app/sidekiq/orders/exit_execution_job.rb`)
- **Parameters**: execution_id, rule_execution_id, instrument_ids
- **Queue**: order_processing
- **Flow**:
  1. Load execution, strategy, api_config
  2. For live mode: verify API authorized + token not expired
  3. Call `ExitOrderCreator` to create orders (with parent-order linking)
  4. For live mode: place each order via PlaceService
  5. For simulation mode: call `Orders::Simulation::FillService`

### EntryOrderCreator (`app/services/orders/entry_order_creator.rb`)
- Respects `daily_max_entry` limit using pessimistic lock (`execution.with_lock`)
- Calculates remaining_slots = daily_max_entry - today_entry_count
- Creates at most remaining_slots orders
- Uses `strategy.entry_transaction_type` (dynamic based on position_type)
- **Idempotency**: `find_or_create_by` + unique DB constraint + `previously_new_record?` check

### ExitOrderCreator (`app/services/orders/exit_order_creator.rb`)
- No daily limit (for exits)
- Links `parent_order` by looking up entry order via `strategy.entry_transaction_type`
- Uses `strategy.exit_transaction_type` (dynamic based on position_type)
- **Idempotency**: same pattern as EntryOrderCreator

### Orders::Simulation::FillService (`app/services/orders/simulation/fill_service.rb`)
- Batch fetch LTPs from Redis (`ltp:{instrument_id}`)
- API fallback for missing LTPs
- Marks orders as completed with `average_price`, `filled_quantity`

### ProcessPostbackJob (`app/sidekiq/orders/process_postback_job.rb`)
- **Parameters**: api_config_id, params
- **Retry**: 3
- Calls `PostbackHandler.call(api_config:, params:)`

### SyncTradesJob (`app/sidekiq/orders/sync_trades_job.rb`)
- **Parameters**: order_id
- **Retry**: 3
- Calls `SyncTradesService.call(order:)`
- Catches RecordNotFound gracefully

## Controller

### Zerodha::PostbackController (`app/controllers/zerodha/postback_controller.rb`)
- Skips authentication and CSRF (webhook endpoint)
- **Before action**: `verify_postback_authenticity` (currently stub)
- **receive action**:
  - Finds api_config by id + user_id; returns 404/401 if not found/unauthorized
  - Enqueues ProcessPostbackJob asynchronously
  - Returns `{ status: "ok" }` immediately (fire-and-forget)
- **Permitted params**: 27+ fields including order_id, status, filled_quantity, average_price, exchange_timestamp

## Database

- **Migration**: `db/migrate/20260203172836_create_orders.rb` — creates orders table
- **Idempotency migration**: `db/migrate/20260207125812_add_unique_index_to_orders.rb` — unique index on (strategies_execution_id, instrument_id, transaction_type) WHERE strategies_execution_id IS NOT NULL

## Specs

| Area | File |
|------|------|
| Order model | `spec/models/order_spec.rb` |
| Trade model | `spec/models/trade_spec.rb` |
| PlaceService | `spec/services/orders/place_service_spec.rb` |
| CancelService | `spec/services/orders/cancel_service_spec.rb` |
| ModifyService | `spec/services/orders/modify_service_spec.rb` |
| SyncTradesService | `spec/services/orders/sync_trades_service_spec.rb` |
| PostbackHandler | `spec/services/orders/postback_handler_spec.rb` |
| StatusMapper | `spec/services/orders/status_mapper_spec.rb` |
| ZerodhaAdapter | `spec/services/orders/adapters/zerodha_adapter_spec.rb` |
| EntryExecutionJob | `spec/sidekiq/orders/entry_execution_job_spec.rb` |
| ExitExecutionJob | `spec/sidekiq/orders/exit_execution_job_spec.rb` |
| EntryOrderCreator | `spec/services/orders/entry_order_creator_spec.rb` |
| ExitOrderCreator | `spec/services/orders/exit_order_creator_spec.rb` |
| Simulation::FillService | `spec/services/orders/simulation/fill_service_spec.rb` |
| ProcessPostbackJob | `spec/sidekiq/orders/process_postback_job_spec.rb` |
| SyncTradesJob | `spec/sidekiq/orders/sync_trades_job_spec.rb` |

## Key Patterns

- **Adapter pattern**: `Base` defines interface, `ZerodhaAdapter` implements it — easy to add new brokers
- **Idempotency (DB-level)**: Unique index on (execution, instrument, transaction_type) prevents duplicate orders even under race conditions
- **Idempotency (app-level)**: `find_or_create_by` + `previously_new_record?` check + `RecordNotUnique` rescue
- **Idempotency (trades)**: `find_or_create` by reference_number prevents duplicate trade records
- **Daily entry limit**: Pessimistic lock on execution record ensures accurate count under concurrency
- **Status change tracking**: Only sets `status_changed_at` when status actually changes — prevents duplicate StatusHistory records and unnecessary notifications
- **Fire-and-forget postback**: Controller immediately returns 200, delegates processing to async job
- **Enum limitations**: sl/sl_m order types, delivery product, ioc/ttl validity are intentionally commented out — do NOT enable without user approval

## Related Modules
- [Strategies](strategies.md) — ScanEntryRuleJob enqueues EntryExecutionJob, ScanExitRuleJob enqueues ExitExecutionJob
- [Notifications](notifications.md) — OrderNotification dispatched on status changes
- [Instruments](instruments.md) — Order belongs_to instrument, exchange resolution for placement
