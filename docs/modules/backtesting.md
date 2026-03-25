# Backtesting Module

Simulate trading strategies against historical OHLCV candle data to evaluate rule performance, position sizing, and risk management configurations before deploying live.

---

## Overview

Backtesting runs entry/exit rules from the same DSL used by live strategies over a user-defined date range and set of instruments. Each backtest produces a trade log and a summary statistics block. It runs fully offline — no broker API calls, no orders placed.

**Key differences from live/simulation strategies:**
- No `Strategies::Execution`, `RuleExecution`, or `Order` records created
- Uses `Instruments::HistoricalCandle` data only (no live ticks)
- Entry/exit evaluated candle-by-candle using `close` price as the simulated execution price
- Stop-loss checked against candle `low` (long) / `high` (short) within the same candle
- Trailing SL moves the trigger up/down as the favorable extreme price updates each candle

---

## Models

### `Backtest` (`app/models/backtest.rb`)

| Column | Type | Notes |
|--------|------|-------|
| `user_id` | bigint FK | Owner |
| `name` | string | Required |
| `entry_rule` | text | Rules DSL — validated via Parser + Validator |
| `exit_rule` | text | Rules DSL — validated via Parser + Validator |
| `position_type` | integer | `long: 1, short: 2` (default: long) |
| `quantity_mode` | integer | `margin_based: 1, fixed: 2` (default: fixed) |
| `quantity` | integer | Shares per trade — required when `fixed` |
| `max_margin_per_order` | decimal(15,2) | Capital per trade — required when `margin_based`; quantity = `floor(margin / entry_price)` |
| `daily_max_entries` | integer | Max entries taken per calendar day across all instruments (optional) |
| `start_date` | date | Required |
| `end_date` | date | Required, must be after `start_date` |
| `stop_loss_enabled` | boolean | default: false |
| `stop_loss_percentage` | decimal(5,2) | 0.1–5.0%; required when `stop_loss_enabled` |
| `trailing_sl_enabled` | boolean | default: false; requires `stop_loss_enabled` |
| `trail_percentage` | decimal(5,2) | 0.1–5.0% trail gap from HWM; required when `trailing_sl_enabled` |
| `trail_step_percentage` | decimal(5,2) | 0.1–5.0% minimum HWM move before trail updates; optional |
| `status` | integer | `pending: 0, running: 1, completed: 2, failed: 3` |
| `summary_stats` | jsonb | Computed metrics — see Statistics Reference below |
| `error_message` | text | Exception detail on failure |
| `started_at` | datetime | Set when status → running |
| `completed_at` | datetime | Set when status → completed or failed |

**Enums:**
- `position_type`: `long: 1, short: 2`
- `quantity_mode`: `margin_based: 1, fixed: 2` (prefix: `quantity_mode_fixed?`, `quantity_mode_margin_based?`)
- `status`: `pending: 0, running: 1, completed: 2, failed: 3`

**Associations:**
- `belongs_to :user`
- `has_many :backtests_instruments` (class: `Backtests::Instrument`, dependent: destroy)
- `has_many :instruments, through: :backtests_instruments`
- `has_many :trades` (class: `Backtests::Trade`, dependent: destroy)
- `accepts_nested_attributes_for :backtests_instruments`

**Key method:**
- `duration_seconds` — `completed_at - started_at`, nil if not finished

---

### `Backtests::Instrument` (`app/models/backtests/instrument.rb`)

Join table linking a backtest to its selected instruments.

| Column | Type |
|--------|------|
| `backtest_id` | bigint FK |
| `instrument_id` | bigint FK |

Unique index on `(backtest_id, instrument_id)`. Populated via `Backtests::Instrument.insert_all` in the controller after save.

---

### `Backtests::Trade` (`app/models/backtests/trade.rb`)

One record per simulated round-trip (entry + exit).

| Column | Type | Notes |
|--------|------|-------|
| `backtest_id` | bigint FK | |
| `instrument_id` | bigint FK | |
| `position_type` | integer | `long: 1, short: 2` — mirrors backtest |
| `quantity` | integer | Shares traded (resolved at entry) |
| `entry_price` | decimal(15,6) | Candle close at entry |
| `entry_timestamp` | datetime | |
| `exit_price` | decimal(15,6) | Candle close (or SL trigger) at exit |
| `exit_timestamp` | datetime | |
| `exit_reason` | integer | `rule: 1, stop_loss: 2, end_of_data: 3` |
| `stop_loss_trigger_price` | decimal(15,6) | Final SL trigger at exit (trailing or fixed) |
| `pnl` | decimal(15,6) | Points P&L per share |
| `pnl_percentage` | decimal(10,4) | P&L as % of entry price |

**Currency P&L** = `pnl * quantity` (not stored; computed at display time or in `summary_stats.total_pnl_amount`).

---

## Domain Services

All in `app/domain/trading_engine/backtesting/`.

### `Runner`

Main orchestrator. Entry: `TradingEngine::Backtesting::Runner.call(backtest:)`.

**Flow per instrument:**
1. Compile entry/exit rule ASTs via `Rules::Parser` → `Rules::Compiler`
2. Merge candle interval dependencies (takes the maximum offset per interval)
3. Determine iteration interval (finest-grained interval needed by rules)
4. Load historical candles for the date range from `Instruments::HistoricalCandle`
5. Build `CandleWindow` for efficient lookback access
6. Build `PositionTracker` with position_type, SL and trailing SL config
7. Iterate candles step-by-step:
   - When **idle**: evaluate entry rule; on match, resolve quantity and open position (skipped if `daily_max_entries` reached for that date)
   - When **open**: update trailing SL HWM, check SL breach, then evaluate exit rule
8. Force-close any open position at end of data (`exit_reason: :end_of_data`)
9. Persist all trades via `Backtests::Trade.insert_all`
10. Compute summary stats via `StatsCalculator`

**Quantity resolution at entry:**
- `fixed` mode: `backtest.quantity`
- `margin_based` mode: `(backtest.max_margin_per_order / entry_price).floor`

**Daily max entries:** tracked via `Hash.new(0)` keyed by date across all instruments; entry skipped if count ≥ `daily_max_entries`.

---

### `CandleWindow`

Manages pre-loaded candle arrays per interval for efficient lookback window access.

- `data_at(interval, step)` — returns a hash keyed by `[indicator, interval]` pairs, each containing the lookback array of candles needed by rules
- `candle_at_step(interval, step)` — single candle dict at a given step
- `iteration_size(interval)` — total steps available
- `min_start_step(interval)` — first step that has enough history to satisfy max offset

---

### `PositionTracker`

Tracks a single position's state (idle ↔ open), computes SL triggers, and handles trailing SL.

**Initialization:** `PositionTracker.new(position_type:, stop_loss_enabled:, stop_loss_percentage:, trailing_sl_enabled:, trail_percentage:, trail_step_percentage:)`

**Key methods:**

| Method | Description |
|--------|-------------|
| `open_position(price:, timestamp:, quantity:)` | Enters position; initializes HWM = entry price, computes initial SL trigger |
| `update_trailing_sl(candle)` | Updates HWM from candle high/low; recalculates SL trigger (only tightens) |
| `check_stop_loss(candle)` | Returns SL trigger price if candle low (long) or high (short) breached it, else nil |
| `close_position(price:, timestamp:, reason:)` | Exits position; returns trade dict with P&L |
| `open?` / `idle?` | State predicates |

**Trailing SL logic:**
- Long: HWM tracks highest candle `high` since entry. SL trigger = `HWM * (1 - trail_percentage / 100)`. HWM only updates when `candle.high > HWM * (1 + trail_step_percentage / 100)` (or any improvement if `trail_step_percentage` is nil).
- Short: LWM (stored as `@hwm`) tracks lowest candle `low`. SL trigger = `LWM * (1 + trail_percentage / 100)`. Updated when `candle.low < LWM * (1 - trail_step_percentage / 100)`.
- SL trigger never moves against the position (only tightens).

---

### `StatsCalculator`

Computes aggregate metrics from the full trade list. Entry: `TradingEngine::Backtesting::StatsCalculator.call(trades)`.

---

## Statistics Reference

All metrics stored in `backtest.summary_stats` (jsonb):

| Key | Description |
|-----|-------------|
| `total_trades` | Total number of completed trades |
| `winning_trades` | Trades with `pnl > 0` |
| `losing_trades` | Trades with `pnl < 0` |
| `win_rate` | `winning_trades / total_trades * 100` (%) |
| `total_pnl` | Sum of `pnl` (points per share) |
| `total_pnl_percentage` | Sum of `pnl_percentage` |
| `total_pnl_amount` | Sum of `pnl * quantity` (currency); present when quantity is set |
| `avg_win` | Average P&L of winning trades (points) |
| `avg_loss` | Average P&L of losing trades (points) |
| `max_win` | Best single trade P&L (points) |
| `max_loss` | Worst single trade P&L (points) |
| `profit_factor` | `gross_profit / gross_loss`; Infinity if no losses |
| `max_drawdown` | Maximum peak-to-trough cumulative P&L decline (points) |
| `max_drawdown_percentage` | Same, in % terms |
| `sharpe_ratio` | Annualized Sharpe (252 trading days; uses `pnl_percentage` series) |
| `expectancy` | `(win_rate * avg_win) - (loss_rate * avg_loss.abs)` |
| `avg_trade_duration` | Mean seconds between entry and exit |
| `rule_evaluation_errors` | Count of rule eval exceptions (only present if > 0) |

---

## Background Job

### `Backtests::RunJob` (`app/sidekiq/backtests/run_job.rb`)

- **Queue**: `default`
- **Lock**: `until_executed`, 30-minute timeout (prevents duplicate runs for the same backtest)
- **Triggered by**: `BacktestsController#run_or_enqueue` when workload > `ASYNC_THRESHOLD` (500 = `instrument_count × trading_days`)
- **Calls**: `TradingEngine::Backtesting::Runner.call(backtest:)`

---

## Controller

### `BacktestsController` (`app/controllers/backtests_controller.rb`)

| Action | Route | Notes |
|--------|-------|-------|
| `index` | `GET /backtests` | Lists all backtests for current user |
| `new` | `GET /backtests/new` | Form (position_type defaults to long) |
| `create` | `POST /backtests` | Validates instrument selection, saves, triggers run |
| `show` | `GET /backtests/:id` | Displays trades and summary stats |
| `destroy` | `DELETE /backtests/:id` | Deletes backtest and all trades |
| `validate_rule` | `POST /backtests/validate_rule` | AJAX — validates rule DSL syntax |

`run_or_enqueue`: if `instrument_count × trading_days > 500`, enqueues `Backtests::RunJob`; otherwise runs `Runner` synchronously in the request.

---

## Execution Flow

```
BacktestsController#create
  → validate instruments selected
  → Backtest.save (status: pending)
  → attach instruments (Backtests::Instrument.insert_all)
  → run_or_enqueue
      ├─ workload ≤ 500 → Runner.call (sync, in request)
      └─ workload > 500 → Backtests::RunJob.perform_async
                              └─ Runner.call (async)

Runner.call(backtest:)
  → update status: running
  → compile_rules (Parser → Compiler)
  → for each instrument:
      → load_candles (HistoricalCandle, date range)
      → CandleWindow.new
      → PositionTracker.new
      → iterate candles:
          idle  → evaluate entry rule → open_position (if daily limit not reached)
          open  → update_trailing_sl → check_stop_loss → evaluate exit rule
          end   → force-close if still open
  → persist_trades (insert_all)
  → StatsCalculator.call → summary_stats
  → update status: completed
```

---

## Specs

| Area | File |
|------|------|
| Backtest model | `spec/models/backtest_spec.rb` |
| Backtests::Instrument | `spec/models/backtests/instrument_spec.rb` |
| Backtests::Trade | `spec/models/backtests/trade_spec.rb` |
| Runner | `spec/domain/trading_engine/backtesting/runner_spec.rb` |
| CandleWindow | `spec/domain/trading_engine/backtesting/candle_window_spec.rb` |
| PositionTracker | `spec/domain/trading_engine/backtesting/position_tracker_spec.rb` |
| StatsCalculator | `spec/domain/trading_engine/backtesting/stats_calculator_spec.rb` |

---

## Related Modules

- [Rule Engine](rule_engine.md) — DSL syntax, Parser, Compiler, Executor used by Runner
- [Instruments](instruments.md) — `Instruments::HistoricalCandle` provides OHLCV data
- [Strategies](strategies.md) — shares the same rule DSL; backtesting mirrors strategy configuration
