# Strategies Module

Trading strategies with state management, daily execution scheduling, and entry/exit rule scanning. Strategies define what rules to evaluate, which instruments to scan, and whether to auto-execute orders.

## Models

### Strategy (`app/models/strategy.rb`)

Audited with `paper_trail` — all changes are versioned.

**AASM State Machine**:
- States: `draft` (initial), `simulation`, `live`, `inactive`
- Events:
  - `go_simulation` — from draft/inactive/live
  - `go_live` — from draft/inactive/simulation
  - `deactivate` — from simulation/live
- `active_mode?` — returns true if simulation or live

**Enums**:
- `entry_order_type`: uses `Order.order_types` with `prefix: true` — market: 1, limit: 2, sl: 3, sl_m: 4. Default: `limit` (2).
- `exit_order_type`: uses `Order.order_types` with `prefix: true` — same values. Default: `sl_m` (4).
- `product_type`: intraday: 1 *(delivery: 2 not yet active)*
- `position_type`: long: 1, short: 2. Determines `entry_transaction_type` (buy/sell) and `exit_transaction_type` (sell/buy).
- `quantity_mode`: margin_based: 1 (default), fixed: 2, margin_capped: 3

Predicate methods generated with prefix: `entry_order_type_market?`, `entry_order_type_limit?`, `entry_order_type_sl?`, `entry_order_type_sl_m?` (and same for `exit_order_type_*`).

**Associations**:
- `belongs_to :user`
- `belongs_to :screener, optional: true` (for screener_based mode)
- `belongs_to :api_configuration, optional: true`
- `has_one :pre_rule_execution` — filtered by system_tag="pre_rule", executed_raw_rule="na"
- `has_one :todays_execution` — today's `Strategies::Execution`
- `has_many :executions` (class: `Strategies::Execution`)
- `has_many :orders`
- `accepts_nested_attributes_for :pre_rule_execution`

**Scopes**:
- `.active_for_execution` — where status in [:simulation, :live]

**Pre-Scan Types**:
- `screener_based` — requires `screener_id` and `run_screener_at`; instruments come from screener results
- `custom` — requires `pre_rule_execution`; instruments come from pre_rule execution's matched instruments

**Key Methods**:
- `instruments_to_scan` — returns instruments from screener or pre_rule, filtered by `available_for_trading`
- `entry_transaction_type` → "buy" (long) / "sell" (short)
- `exit_transaction_type` → "sell" (long) / "buy" (short)
- `is_custom?` / `is_screener_based?`
- `stop_loss_active?` — true when `active_mode? && stop_loss_enabled?` (both live and simulation)
- `trailing_sl_active?` — true when `active_mode? && stop_loss_enabled? && trailing_sl_enabled?` (both live and simulation)

**Validations**:
- Screener-based: screener_id and run_screener_at required
- Custom: pre_rule_execution required
- Active mode (simulation/live): api_configuration, entry_order_type, exit_order_type, product_type required
- Active mode + `fixed` or `margin_capped`: `quantity` required (integer, > 0)
- Active mode + `margin_based` or `margin_capped`: `max_margin_per_order` required (> 0)
- `max_margin_per_order`: must be > 0 when present (nullable at DB level)
- `stop_loss_percentage`: required when `stop_loss_enabled?`; 0.1-5.0
- `trailing_sl_enabled`: requires `stop_loss_enabled` to be true
- `trail_percentage`: required when `trailing_sl_enabled?`; 0.1-5.0
- `trail_step_percentage`: optional (nil = no throttle); when set, SL only updates if HWM moves ≥ this % (0.1-5.0)
- `daily_max_entry`: integer > 0; must not exceed user's plan limit (`validate_daily_max_entry_within_plan_limit`)
- Entry/exit rules validated via `Rules::Parser` + `Rules::Validator`
- api_configuration must belong to same user

**Callbacks**:
- `before_save :clear_redundant_pre_scan_data` — nullifies screener data for custom mode (and vice versa)
- `before_save :clear_redundant_quantity_data` — clears `max_margin_per_order` when `fixed` mode, clears `quantity` when `margin_based` mode; both kept for `margin_capped`

### Strategies::Execution (`app/models/strategies/execution.rb`)
- **Purpose**: Daily execution record per strategy
- **Columns**: strategy_id, initiated_at
- **Associations**:
  - `belongs_to :strategy`
  - `has_many :entry_rule_executions` — filtered by system_tag="entry_rule"
  - `has_many :entered_instruments` — instruments from entry rule matches
  - `has_many :exit_rule_executions` — filtered by system_tag="exit_rule"
  - `has_many :exited_instruments` — instruments from exit rule matches
  - `has_many :orders`
  - `has_many :entry_orders` — orders where parent_order_id is nil
  - `has_many :exit_orders` — orders where parent_order_id is present
- **Key Methods**:
  - `instruments_pending_exit` — instruments with completed (or partially-filled cancelled) entry orders, no active rule-based exit orders (`pending/placed/open/trigger_pending`, `stop_loss: false`), and no completed exit orders. Stop-loss orders do not block. Used by ScanExitRuleJob in active mode.

### RuleExecution (`app/models/rule_execution.rb`)
- **Purpose**: Records each rule evaluation result
- **Columns**: executed_raw_rule (DSL string), system_tag (pre_rule/entry_rule/exit_rule), execution_time_in_seconds
- **Associations**:
  - `belongs_to :source, polymorphic: true` (Strategy for pre-rules, Strategies::Execution for entry/exit)
  - `has_many :rule_executions_instruments`
  - `has_many :instruments` (through: :rule_executions_instruments)
  - `has_many :rule_execution_notifications`

### RuleExecutions::Instrument (`app/models/rule_executions/instrument.rb`)
- Junction table: links RuleExecution to matched Instruments
- `has_one :order` — one order per rule-instrument match
- Table prefix: `rule_executions_` (via namespace module)

### MarketIndex (`app/models/market_index.rb`)

Groups instruments by market index (e.g. "Nifty 50", "Nifty 500") for filtering in the instrument picker.

- **Enums**: `exchange` — `nse: 1, bse: 2`
- **Associations**: `has_many :market_indices_instruments`, `has_many :instruments, through: :market_indices_instruments`
- **Validations**: `title` presence
- **Unique index**: `(title, exchange)`

### MarketIndices::Instrument (`app/models/market_indices/instrument.rb`)

Join table between `MarketIndex` and `Instrument`.

- `belongs_to :market_index`, `belongs_to :instrument`
- Unique DB constraint on `(market_index_id, instrument_id)`

Populated by `Instruments::Imports::DataProvider::NseIndexImporterService`, which fetches CSV constituent lists from niftyindices.com and upserts memberships.

## Background Jobs

### ScheduleExecutionJob (`app/sidekiq/strategies/schedule_execution_job.rb`)
- **Cron**: Every 5 minutes during 09:00-15:00
- **Queue**: strategy_execution | **Lock**: until_executed, 5min timeout
- **Gate**: `TradingDay.active?`
- **Logic**:
  1. Load simulation strategies + live strategies with an active `api_configuration`
  2. For each qualifying strategy:
     - Gets or creates today's `Strategies::Execution`
     - Always enqueues `ScanExitRuleJob`
     - Enqueues `ScanEntryRuleJob` only if `strategy.user.can_place_order_today?` (plan daily limit check)

### ScanEntryRuleJob (`app/sidekiq/strategies/scan_entry_rule_job.rb`)
- **Parameters**: `execution_id`
- **Lock**: until_executed, 5min timeout, unique by execution_id
- **Logic**:
  1. Skip if after 3 PM (Asia/Kolkata)
  2. Skip if `strategy.user.can_place_order_today?` is false (plan daily limit)
  3. Get instruments via `strategy.instruments_to_scan`
  4. Evaluate `strategy.entry_rule` via `TradingEngine::Rules::Evaluation`
  5. Create `RuleExecution` record (system_tag="entry_rule")
  6. Bulk insert matched instruments (`RuleExecutions::Instrument.insert_all`)
  7. If `strategy.active_mode?`: enqueue `Orders::EntryExecutionJob`

### ScanExitRuleJob (`app/sidekiq/strategies/scan_exit_rule_job.rb`)
- **Parameters**: `execution_id`
- Similar to ScanEntryRuleJob, but with key differences:
  - Uses `strategy.exit_rule`, system_tag="exit_rule", enqueues `Orders::ExitExecutionJob`
  - **No 3 PM cutoff** — runs at any time so positions can exit even after 3 PM
  - **Instrument selection is conditional on strategy mode**:
    - `active_mode?` (simulation/live): uses `execution.instruments_pending_exit` — only instruments with a completed entry order, no active rule-based exit order, and no completed exit order (SL orders do not block)
    - Draft mode: uses `execution.entered_instruments` (rule-based, no orders exist)
  - **Entry prices context**: collects `{ instrument_id => average_price }` from active entry orders (excluding those whose exits are already completed) and passes them as `context: { entry_prices: }` to `TradingEngine::Rules::Evaluation`
  - **SL recovery**: calls `recover_pending_sl_orders(execution)` before scanning when `active_mode?`. For simulation this is a no-op (simulation SL orders are created with `trigger_pending` status directly, never `pending`). For live, retries `PlaceService.call` on any pending SL orders that failed initial placement
  - **Telegram notification**: dispatches exit rule notification (rule execution + user) after matching instruments are found

## Controller

### StrategiesController (`app/controllers/strategies_controller.rb`)
- **Filter**: `require_non_admin`
- **Actions**: index, show, new, edit, create, update, destroy, deploy, deactivate, todays_execution, instruments, validate_rule
- **index**: Loads strategies with optional `?status=` filter; computes per-strategy PnL stats (`compute_strategy_pnl_stats`)
- **show**: Loads `@todays_execution`, entry/exit rule executions, and pre-rule instrument data (LTP + candle snapshot) when custom mode
- **todays_execution** / **instruments**: Partial renders (layout: false) for the show page's turbo frames
- **validate_rule**: JSON endpoint (`POST /strategies/validate_rule`) — parses + validates rule DSL, returns `{ valid: true }` or `{ valid: false, error: "..." }`
- **Deploy action**: Accepts `mode` param (live/simulation), enforces plan limits (`can_create_live_strategy?` / `can_create_simulation_strategy?`), calls `go_live!` or `go_simulation!`
- **Create action**: Enforces plan strategy limit (`can_create_strategy?`) before saving
- **Deactivate action**: Calls `deactivate!` AASM event
- **Set prerequisites**: Loads `@market_indices`, `@screeners`, `@pre_rule_execution`, `@instruments_json` (available-for-trading instruments with index memberships as JSON), and `@selected_instrument_ids` for form display
- **Permitted params**: name, description, entry_rule, exit_rule, pre_scan_type, screener_id, run_screener_at, api_configuration_id, entry_order_type, exit_order_type, product_type, position_type, quantity_mode, quantity, max_margin_per_order, daily_max_entry, stop_loss_enabled, stop_loss_percentage, trailing_sl_enabled, trail_percentage, trail_step_percentage, pre_rule_execution_attributes

## Views

- `app/views/strategies/index.html.haml` — list with status badges and action buttons
- `app/views/strategies/show.html.haml` — details, execution history, and stop-loss configuration (stop_loss_enabled + stop_loss_percentage + trailing_sl_enabled + trail_percentage + trail_step_percentage, conditionally shown)
- `app/views/strategies/new.html.haml` / `edit.html.haml`
- `app/views/strategies/_form.html.haml` — main form with nested cards
- `app/views/strategies/_order_config.html.haml` — API config, order type, product type, quantity
- `app/views/strategies/_instruments_selection.html.haml` — dual-panel instrument picker (Stimulus `instrument-picker` controller) with index filter checkboxes and search
- `app/views/strategies/_status_selection.html.haml` — radio buttons for states
- `app/views/strategies/_status.html.haml` — badge display

## Execution Flow

```
ScheduleExecutionJob (cron, every 5 min)
    ↓ gate: TradingDay.active?
    ↓ simulation strategies + live strategies with active api_configuration
Strategies::Execution (find or create today's record)
    ↓ always enqueue exit; skip entry if daily order limit reached
┌─ ScanEntryRuleJob ──────────────────────────┐
│  skip if after 3 PM or daily limit reached   │
│  instruments_to_scan (screener or custom)    │
│  → Rules::Evaluation (entry_rule)            │
│  → RuleExecution + matched instruments       │
│  → if active_mode: EntryExecutionJob         │
└──────────────────────────────────────────────┘
┌─ ScanExitRuleJob ────────────────────────────┐
│  recover_pending_sl_orders (live only)        │
│  if active_mode:                              │
│    instruments_pending_exit (order-based)     │
│  else:                                        │
│    entered_instruments (rule-based)           │
│  → Rules::Evaluation (exit_rule, entry_prices)│
│  → RuleExecution + matched instruments        │
│  → Telegram notification                      │
│  → if active_mode: ExitExecutionJob           │
└──────────────────────────────────────────────┘
```

## Specs

| Area | File |
|------|------|
| Strategy model | `spec/models/strategy_spec.rb` |
| RuleExecution model | `spec/models/rule_execution_spec.rb` |
| ScheduleExecutionJob | `spec/sidekiq/strategies/schedule_execution_job_spec.rb` |
| ScanEntryRuleJob | `spec/sidekiq/strategies/scan_entry_rule_job_spec.rb` |
| ScanExitRuleJob | `spec/sidekiq/strategies/scan_exit_rule_job_spec.rb` |

## Key Patterns

- **Daily execution record**: One `Strategies::Execution` per strategy per day — prevents duplicate scheduling
- **Entry feeds exit**: In draft mode, exit scanning evaluates instruments that matched entry today. In active mode (simulation/live), exit scanning uses order state — only instruments with completed (or partially-filled cancelled) entry orders, no active rule-based exit orders, and no completed exit orders (SL-only orders do not block)
- **Plan limits**: `ScheduleExecutionJob` skips `ScanEntryRuleJob` if the user has reached their daily order limit; `create` and `deploy` actions enforce strategy count limits per plan
- **TradingDay gate**: `ScheduleExecutionJob` checks `TradingDay.active?` before doing work
- **Conditional order placement**: Orders only created when `active_mode?` (simulation or live)
- **Polymorphic rule execution**: Same `RuleExecution` model serves screeners (pre-rules) and strategies (entry/exit)
- **Nested attributes**: Strategy form uses `accepts_nested_attributes_for :pre_rule_execution` for custom mode instrument selection

## Related Modules
- [Rule Engine](rule_engine.md) — evaluates entry/exit rules
- [Screeners](screeners.md) — provides instruments for screener_based strategies
- [Orders](orders.md) — receives order placement signals from scan jobs
- [Notifications](notifications.md) — dispatches rule match alerts
