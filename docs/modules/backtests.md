# Backtests Module

Historical simulation engine that replays market data against entry/exit rules to evaluate strategy performance. Backtests run bar-by-bar over a user-selected date range, record all trades, and produce a summary statistics report.

## Models

### Backtest (`app/models/backtest.rb`)

**Enums**:
- `status`: pending: 0, running: 1, completed: 2, failed: 3
- `position_type`: long: 1, short: 2 — determines buy/sell direction
- `quantity_mode` (prefix: true): margin_based: 1, fixed: 2, margin_capped: 3

**Associations**:
- `belongs_to :user`
- `has_many :backtests_instruments` (`Backtests::Instrument`) — join table
- `has_many :instruments, through: :backtests_instruments`
- `has_many :trades` (`Backtests::Trade`) — one record per simulated round-trip

**Key attributes**:
- `name`, `start_date`, `end_date` — identification and date range
- `entry_rule`, `exit_rule` — Rules DSL strings; `exit_rule` is optional
- `quantity` — fixed quantity (required for `fixed` and `margin_capped` modes)
- `max_margin_per_order` — capital ceiling per order (required for `margin_based` and `margin_capped` modes)
- `daily_max_entries` — optional cap on entries per day across all instruments
- `stop_loss_enabled`, `stop_loss_percentage` — fixed stop-loss (0.1–100%)
- `trailing_sl_enabled`, `trail_percentage`, `trail_step_percentage` — trailing stop-loss (requires `stop_loss_enabled`)
- `summary_stats` — JSON column populated at completion by `SummaryCalculator`
- `started_at`, `completed_at`, `error_message` — lifecycle timestamps and failure details

**Validations**:
- `end_date` must be >= `start_date`
- `trailing_sl_enabled` requires `stop_loss_enabled`
- Entry and exit rules are parsed and validated via the Rules DSL pipeline on save

### Backtests::Instrument (`app/models/backtests/instrument.rb`)

Join model: `belongs_to :backtest`, `belongs_to :instrument`. Populated via `insert_all` when a backtest is created or updated.

### Backtests::Trade (`app/models/backtests/trade.rb`)

One record per completed simulated trade (entry + exit pair).

**Enums**:
- `exit_reason`: exit_rule: 1, stop_loss: 2, trailing_sl: 3, end_of_backtest: 4
- `position_type`: long: 1, short: 2

**Key attributes**:
- `entry_price`, `entry_timestamp`, `exit_price`, `exit_timestamp`
- `quantity`, `pnl`, `pnl_percentage`
- `stop_loss_trigger_price` — snapshot of the SL price at entry

**Scopes**: `winners` (pnl > 0), `losers` (pnl < 0), `closed` (exit_timestamp present)

---

## Domain Classes

### TradingEngine::CandleLoader (`app/domain/trading_engine/candle_loader.rb`)

Used by `Backtest::RunnerService` for both warm-up and forward bar queue loading. See [candle_aggregation.md](candle_aggregation.md) for full API.

`RunnerService` makes two calls:
- **Warm-up** (`load_candles_before_start_date`): loads historical candles up to `start_date - 1` to satisfy indicator dependencies
- **Forward queue** (`load_candles_from_start_date`): loads minute bars from `start_date` to `end_date` as a pop-able queue; the runner consumes from the back (oldest first, DESC order) to drive the simulation chronologically

---

## Services

### Backtest::RunnerService (`app/services/backtest/runner_service.rb`)

Orchestrates the full simulation. Called synchronously from the controller (or via `Backtests::RunJob`).

**Entry point**: `Backtest::RunnerService.call(backtest:)`

**Execution flow**:
1. Sets status to `running`
2. Compiles entry and exit rules via `Parser → Validator → Compiler`
3. Merges dependencies from both rule plans (takes max offset per interval key)
4. Loads past candles (before `start_date`) for indicator warm-up via `CandleLoader`
5. Loads future candles (from `start_date` to `end_date`) as a forward-looking bar queue
6. Runs the simulation loop (see below)
7. Calls `SummaryCalculator` and updates the backtest with `status: :completed` and `summary_stats`
8. On any error: sets `status: :failed` with `error_message` and re-raises

**Simulation loop** (per trading day, 09:10–15:25 IST, stepping 1 minute at a time):

For each instrument at each timestamp:
1. **Consume current bar**: Pops the matching minute bar from the future-candles queue and updates the rolling day candle in `@past_candles` (updates high/low/close for the current date, or prepends a new day entry if the date changed)
2. **Exit pass** (if a position is open): Checks exit conditions in priority order — trailing SL → fixed SL → exit rule. If triggered, resolves exit price and records the trade
3. **Entry pass** (if no open position): Checks `daily_max_entries` cap, evaluates entry rule, resolves next-bar open as entry price, calculates quantity, and opens a new `OpenPosition`

**Position management**: `open_positions` hash (`instrument_id => OpenPosition`). Only one open position per instrument at a time. Entry fires on the signal bar; fill occurs at the open of the next bar.

**Exit price resolution**:
- `stop_loss` → `stop_loss_trigger_price`
- `trailing_sl` → `trailing_sl_trigger` (current HWM-based trigger)
- `exit_rule` or `end_of_backtest` → `current_bar["close"]`

**Trailing SL logic** (`update_and_check_trailing_sl!`):
- Long: HWM tracks the highest close; trigger = `close * (1 - trail_pct/100)`. Triggered when `bar["low"] <= trigger`
- Short: HWM tracks the lowest close; trigger = `close * (1 + trail_pct/100)`. Triggered when `bar["high"] >= trigger`
- `trail_step_percentage`: trigger only moves when the new trigger differs from the current trigger by at least this percentage (prevents micro-adjustments)

**Quantity calculation** (per `quantity_mode`):
- `fixed` → `quantity`
- `margin_based` → `floor(max_margin_per_order / entry_price)`
- `margin_capped` → `min(quantity, floor(max_margin_per_order / entry_price))`

Trades are bulk-inserted with `Backtests::Trade.insert_all` after the loop completes.

### Backtest::SummaryCalculator (`app/services/backtest/summary_calculator.rb`)

Computes aggregate performance statistics from all trades. Returns a hash stored in `backtest.summary_stats`.

**Entry point**: `Backtest::SummaryCalculator.call(backtest:)`

**Metrics calculated**:

| Key | Description |
|-----|-------------|
| `total_trades` | Total number of completed trades |
| `winning_trades` | Trades with pnl > 0 |
| `losing_trades` | Trades with pnl < 0 |
| `win_rate` | Percentage of winning trades |
| `total_pnl` | Sum of all pnl values |
| `average_pnl_per_trade` | Mean pnl across all trades |
| `average_win` | Mean pnl of winning trades |
| `average_loss` | Mean pnl of losing trades |
| `profit_factor` | `sum(winners) / abs(sum(losers))`; `nil` if no trades or only winners; `0.0` if only losers |
| `max_consecutive_wins` | Longest win streak |
| `max_consecutive_losses` | Longest loss streak |
| `max_drawdown` | Peak-to-trough cumulative pnl drop (negative value) |
| `max_drawdown_percentage` | Same but using `pnl_percentage` values |
| `sharpe_ratio` | Annualised Sharpe (requires ≥ 30 trades; `nil` otherwise) — uses `sqrt(252)` annualisation factor |
| `expectancy` | `(win_rate × avg_win) + (loss_rate × avg_loss)` — expected pnl per trade |

Returns `{ total_trades: 0 }` when there are no trades.

---

## Value Object

### Backtest::OpenPosition (`app/services/backtest/open_position.rb`)

Plain Ruby struct representing an in-flight simulated position. Not persisted.

**Attributes**:
- `instrument_id`, `entry_timestamp`, `entry_price`, `quantity`, `position_type` (read-only)
- `stop_loss_trigger_price`, `trailing_sl_trigger`, `trailing_sl_hwm` (read-write)

**Predicates**: `long?`, `short?`

---

## Background Job

### Backtests::RunJob (`app/sidekiq/backtests/run_job.rb`)

Queue: `backtests`. Retry: **0** (no auto-retry).

No retry is intentional: a partially run backtest with inserted trades cannot safely be retried without first clearing existing trade records (which the `rerun` controller action does explicitly).

**Guard**: skips silently if the backtest is already `completed` or `running`.

Calls `Backtest::RunnerService.call(backtest:)`.

---

## Controller

### BacktestsController (`app/controllers/backtests_controller.rb`)

Standard CRUD controller scoped to `current_user.backtests`. Key behaviours:

- **create / update**: Validates instrument selection before the transaction; uses `insert_all` to attach instruments. Runs the backtest synchronously via `run_or_enqueue` after saving (errors are rescued and the user is redirected to the show page to see the failure).
- **destroy**: Blocked if the backtest is `running` (returns 409 for JSON).
- **rerun**: Clears existing trades and `summary_stats`, resets status to `pending`, then re-runs. Useful after editing rules or instruments on a failed backtest.
- **validate_rule** (JSON endpoint): Parses and validates a rule string without saving; returns `{ valid: true }` or `{ valid: false, error: "..." }`.

### Backtests::TradesController (`app/controllers/backtests/trades_controller.rb`)

Paginated trade log for a specific backtest (`limit: 50`, ordered by `entry_timestamp`). Scoped to `current_user.backtests` to prevent cross-user access.

---

## Data Flow

```
User submits form
       │
       ▼
BacktestsController#create
  ├─ Validate instruments
  ├─ Save Backtest + attach Backtests::Instruments
  └─ Backtest::RunnerService.call
         │
         ▼
    mark_running!
         │
         ▼
    compile_rules          (Parser → Validator → Compiler for entry & exit)
         │
         ▼
    load_candles_before_start_date   (CandleLoader — warm-up data)
    load_candles_from_start_date     (CandleLoader — full bar queue)
         │
         ▼
    run_simulation (bar-by-bar loop)
      ├─ consume current bar → update day candle
      ├─ exit pass  → SL / TSL / exit rule check
      └─ entry pass → rule evaluation → OpenPosition
         │
         ▼
    Backtests::Trade.insert_all
         │
         ▼
    Backtest::SummaryCalculator.call
         │
         ▼
    backtest.update!(status: :completed, summary_stats: stats)
```

---

## Key Design Decisions

**Next-bar fill**: Entry signals fire at bar T; the position is filled at the open of bar T+1. This avoids look-ahead bias from entering at the close of the signal bar.

**No future data leakage**: The day candle at offset 0 is always synthesized from intraday bars accumulated up to the current evaluation timestamp. The raw EOD candle (which contains the full day's close) is never used for `day[0]` during simulation.

**Single position per instrument**: The runner holds at most one open position per instrument at a time. A new entry signal is ignored if a position is already open on that instrument.

**Exit priority**: Trailing SL is checked before fixed SL, which is checked before the exit rule. This means trailing SL always wins if both would trigger on the same bar.

**No auto-retry on failure**: `Backtests::RunJob` sets `retry: 0`. A failed backtest with partial trade records must be explicitly re-run via the `rerun` action (which clears trades first).

**Bulk insert**: Trades are accumulated in a `trades_buffer` array throughout the simulation and bulk-inserted in a single `insert_all` call at the end, avoiding N+1 writes.
