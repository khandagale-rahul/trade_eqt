# Rule Engine Module

Custom DSL for defining trading rules. The engine parses rule expressions, validates them, compiles into execution plans, and evaluates against market data for each instrument.

## Pipeline Overview

```
Rule String (DSL)
    ↓ Parser (Ripper S-expression → AST)
AST (nested hash with :op/:fn/:parameters or :type/:condition/:true_branch/:false_branch)
    ↓ Validator (whitelist checks)
Validated AST
    ↓ Compiler (AST → execution plan + dependencies)
Execution Plan + Dependencies hash
    ↓ RedisCandleLoader (Redis → candle data for instruments present in cache)
    ↓ CandleLoader (SQL → candle data for instruments missing from Redis cache)
Candle Data per instrument
    ↓ Executor (walks plan tree, evaluates per instrument)
Array of matched instrument IDs
```

## DSL Syntax

```ruby
# OHLC indicators: fn_name(interval, offset)
close('day', 1) > 100                    # Previous day close > 100
close('day', 0) > open('day', 0)         # Today's green candle
high('5minute', 1) > high('5minute', 2)        # Higher high on 5-min chart

# Moving average indicators: fn_name(interval, period)
sma('day', 20) > sma('day', 50)          # Golden cross (SMA20 above SMA50)
close('day', 0) > sma('day', 200)        # Price above 200-day SMA
ema('day', 9) > ema('day', 21)           # EMA crossover
ema('5minute', 9) > close('5minute', 0)  # Short-term EMA above current price

# Live data indicators
ltp() > close('day', 1)                  # Last traded price above previous close

# Exit-rule-only indicators (only valid in strategy exit rules)
ltp() > entry_price() * 1.02            # Take profit: 2% above entry price
ltp() < entry_price() * 0.98            # Stop loss: 2% below entry price

# Time-based indicators
current_time() > parse_time(9, 30)       # After 9:30 AM

# Oscillators / volatility
rsi('day', 14) < 30                      # Oversold on daily RSI
macd('5minute', 12, 26) > 0             # Bullish MACD momentum
atr('day', 14) > 10                      # High volatility day
adx('day', 14) > 25                      # Strong trend

# Volume / VWAP
ltp() > vwap('5minute')                  # Price above intraday VWAP
close('day', 0) > vwma('day', 20)       # Close above volume-weighted MA
volume('5minute', 0) > volume('5minute', 1)  # Volume expanding

# Stochastic
stoch_k('day', 14) < 20                 # Oversold on daily stochastic

# Pivot points (based on previous candle)
ltp() > pivot('day')                     # Price above daily pivot
ltp() > pivot_r1('day')                 # Breakout above first resistance
ltp() < pivot_s1('day')                 # Breakdown below first support

# Math operations
close('day', 0) + open('day', 0) > 200

# Logical operators
close('day', 0) > 100 && ltp() > close('day', 1)
close('day', 0) > 100 || close('day', 0) < 50
```

**Allowed operators**: `<`, `>`, `<=`, `>=`, `==`, `!=`, `&&`, `||`, `+`, `-`, `*`, `/`, `%`

**Allowed intervals**: `day` `5minute` `15minute`

### Variable assignments

Variables can be assigned at the top level to avoid repeating indicator calls. They are resolved and substituted during parsing — the rest of the pipeline (Validator, Compiler, Executor) sees only ordinary AST nodes and requires no changes.

```ruby
# Assign an indicator result
prev_close = close('day', 1)
prev_close > 100

# Use in arithmetic
threshold = close('day', 1) * 1.02
ltp() > threshold

# Use on both sides
pc = close('day', 1)
pc > 100 && pc < 200

# Multiple variables
pc = close('day', 1)
po = open('day', 1)
pc > po

# Top-level variable visible inside branches
prev_close = close('day', 1)
if ltp() > prev_close
  ltp() > prev_close * 1.02
else
  ltp() < prev_close * 0.98
end
```

**Constraints:**
- Assignments are allowed at the **top level** and inside **`if`/`elsif`/`else` branches** — not inside arbitrary expressions (e.g. `(x = ...) > 100`)
- Each block (top level or branch) must **end with a boolean expression**, not an assignment
- The top level must contain exactly **one** non-assignment expression — multiple expressions raise a parse error
- Variables must be **defined before use** — undefined references raise a parse error at parse time
- Variable names cannot conflict with **indicator names** (e.g. `close`, `ltp`) or **Ruby keywords** (e.g. `if`, `end`)

**Scoping rules:**
- Top-level variables are visible inside all branches
- Branch-assigned variables are **scoped to their branch** — not visible in sibling branches or after the `if` block
- The **same variable name can be assigned independently** in sibling branches (true-branch and false-branch are separate scopes)
- A top-level variable **cannot be reassigned** inside a branch — doing so raises a parse error

```ruby
# VALID — same name in sibling branches (independent scopes)
if close('day', 0) > 200
  threshold = close('day', 1) * 1.05
  close('day', 0) > threshold
else
  threshold = close('day', 1) * 1.02   # OK — different scope from above
  close('day', 0) > threshold
end

# INVALID — x is assigned in true-branch, not visible in false-branch
if ltp() > close('day', 1)
  x = close('day', 1) * 1.02
  ltp() > x
else
  ltp() < x        # ERROR: Undefined variable 'x'
end

# INVALID — cannot reassign a top-level variable inside a branch
prev_close = close('day', 1)
if ltp() > prev_close
  prev_close = close('5minute', 1)   # ERROR: already assigned and cannot be reassigned
  ltp() > prev_close
end
```

### Conditional branching (if/elsif/else)

Rules support `if`/`elsif`/`else` blocks. The result of the taken branch becomes the rule's result. If the condition is false and there is no `else`, the rule evaluates to `false` (instrument not selected).

```ruby
# if with no else — false when condition not met
if ltp() > close('day', 1)
  ltp() > close('day', 1) * 1.02
end

# if/else — one branch always fires
if ltp() > close('day', 1)
  ltp() > close('day', 1) * 1.02
else
  ltp() < close('day', 1) * 0.98
end

# if/elsif/else — conditions checked in sequence
if close('day', 0) > 200
  close('day', 0) > close('day', 1) * 1.05
elsif close('day', 0) > 100
  close('day', 0) > close('day', 1) * 1.02
else
  close('day', 0) > close('day', 1)
end

# assignments inside a branch — avoids repeating indicator calls
if ltp() > close('day', 1)
  threshold = close('day', 1) * 1.02
  ltp() > threshold
end
```

**Constraints:**
- Each branch body must end with exactly **one** boolean expression — multiple non-assignment expressions in a branch raise a parse error
- The condition must be a comparison or logical expression (`<`, `>`, `<=`, `>=`, `==`, `!=`, `&&`, `||`) — arithmetic expressions (e.g. `ltp() + 100`) fail validation
- Branch variables are scoped to their branch — see [Variable assignments](#variable-assignments) for full scoping rules

## Services

### Rules::Parser (`app/domain/trading_engine/rules/parser.rb`)
- **Entry**: `.parse(expression)` (class method)
- Uses Ruby's `Ripper` for AST generation from S-expressions
- Processes all top-level statements; `:assign` nodes are resolved and substituted inline — variable references (`var_ref`/`vcall`) are replaced with deep clones of the stored subtree
- Recursively traverses tree, producing nested hashes:
  - Binary ops: `{ op: '>', left: {...}, right: {...} }`
  - Functions: `{ fn: 'close', parameters: ['day', 1] }`
  - Conditionals: `{ type: :if, condition: {...}, true_branch: {...}, false_branch: {...} | nil }`
  - Literals: raw Numeric values
- `elsif` nodes share the same structure as `if` and are nested as the `false_branch` of the parent
- Top level must have exactly one non-assignment expression — raises `RuntimeError` if multiple are found
- Each branch body must contain exactly one non-assignment expression — raises `RuntimeError` if multiple are found
- **Branch scoping**: `@variables` and `@assigned_names` are snapshot-and-restored around each branch body — branch assignments don't leak into sibling branches or back to the top level; top-level variables are visible in all branches
- Tracks `@max_candles_to_load` for each indicator function (tracked at assignment time, so candle requirements from branch variables are always registered regardless of which branch runs)
- Raises `RuntimeError` for: invalid syntax (`Ripper` returns nil), undefined variable reference, variable name conflicts with indicator or Ruby keyword, reassignment within the same scope, assignment inside an expression, rule or branch ending with an assignment, multiple non-assignment expressions at top level or in a branch

### Rules::Validator (`app/domain/trading_engine/rules/validator.rb`)
- **Entry**: `.call(ast, rule_type: nil)` (returns true or raises `Rules::ValidationError`)
- Validates:
  - Root must be a boolean expression (comparison/logical operator) or a conditional (`type: :if`)
  - Operators must be in whitelist: `< > <= >= == != && || * / + - %`
  - Function names are checked **dynamically** via `TechnicalIndicators::Registry.include?(fn)` — always in sync with the Registry, even after `Registry.reload!`
  - Argument count must match the indicator's `value` method parameter range (required..total)
  - Intervals must be in allowed list: `day`, `5minute`, `15minute`
  - Conditional condition must use a boolean operator (`< > <= >= == != && ||`) — arithmetic conditions (e.g. `ltp() + 100`) are rejected
  - All branches (condition, true_branch, false_branch) are validated recursively
  - **Rule-type restriction**: If an indicator defines `ALLOWED_RULE_TYPES`, it is only valid when `rule_type` is in that list. If the `rule_type` does not match (including `nil`), a `ValidationError` is raised. Currently `entry_price` defines `ALLOWED_RULE_TYPES = [:exit]` — it is blocked in entry rules, screener rules, and any context that doesn't pass `rule_type: :exit`
- Raises `Rules::ValidationError` on any failure

### Rules::Compiler (`app/domain/trading_engine/rules/compiler.rb`)
- **Entry**: `.call(ast)` (class method)
- Transforms AST into an execution plan; each node gets an explicit `:type`:
  - `{ type: :binary, op: '>', left: {...}, right: {...} }`
  - `{ type: :indicator, name: 'close', parameters: ['day', 1], key: ['close', 'day', 1] }`
  - `{ type: :conditional, condition: {...}, true_branch: {...}, false_branch: {...} | nil }`
  - Literals remain as raw `Integer`/`Float`
- Top-level compiled node gets a `:dependencies` key attached: `{ ['close', 'day'] => 2 }`
- Dependency extraction **delegates to each indicator class** via `klass.compute_dependency(fn_name, parameters, dependencies)` — no hardcoded indicator knowledge remains in the Compiler; if no class is found (or the class lacks `compute_dependency`), falls back to `["close", "day"] => 1`
- Traverses **all** branches of conditionals so candle requirements from every branch are collected upfront

### Rules::Executor (`app/domain/trading_engine/rules/executor.rb`)
- **Entry**: `.call(plan:, instrument_id:, data:)` (class method)
- Walks compiled plan tree recursively via `eval_node`
- Uses `OPERATOR_MAP` — a frozen hash of safe lambdas, one per operator (no `eval`)
- **Short-circuit evaluation**: `&&` returns `false` immediately if left side is falsy; `||` returns `true` immediately if left side is truthy — right side is never evaluated in those cases
- **Conditional evaluation**: evaluates `condition`; takes `true_branch` if truthy, `false_branch` if present and condition is falsy, otherwise returns `false`
- **Nil-safety**: if either operand resolves to `nil`, the binary expression returns `false` (prevents comparison errors on missing data)
- Only the taken branch is evaluated (the other branch is never executed)
- Resolves indicators via `TechnicalIndicators::Registry.class_for(name)` — raises `SecurityError` for unknown names
- Per-instrument `indicator_cache` in `@context` prevents redundant indicator calls within a single evaluation
- Operator errors (e.g. type mismatch) are caught, reported to Sentry, and return `false` rather than raising

### Rules::ValidationError (`app/domain/trading_engine/rules/validation_error.rb`)
- Custom exception: `Rules::ValidationError < StandardError`

### Rules::Evaluation (`app/domain/trading_engine/rules/evaluation.rb`)
- **Entry**: `.call` (instance method, returns Array of matched instrument IDs)
- **Orchestrator** — ties the full pipeline together:
  1. Parse → Validate → Compile
  2. Load candle data in batches of 1500 using a two-tier strategy:
     - `TradingEngine::RedisCandleLoader` fetches data for all instruments from Redis
     - `TradingEngine::CandleLoader` (SQL) fetches only the instruments missing any required intervals from Redis
     - Results are merged — Redis data is preferred, SQL fills the gaps
  3. Evaluate each instrument in the batch; instruments with no candle data are skipped
  4. Return array of matching instrument IDs
- Catches per-instrument errors and reports to Sentry

## Technical Indicators (`app/domain/trading_engine/technical_indicators/`)

### Base Class (`base.rb`)
- Constructor: `initialize(instrument_id:, data:, context: {})`
- Abstract method: `value(*args)` — subclasses must implement
- Helpers:
  - `normalize_interval(interval)` / `normalize_offset(offset)`
  - `candles(interval)` — array for interval, raises KeyError if missing
  - `candle_at(interval, offset)` — specific candle, raises IndexError if missing
  - `cache_fetch(key)` — memoizes with `instrument_id:key` to prevent cross-instrument pollution
- **Self-describing class methods** (override in subclasses as needed):
  - `compute_dependency(fn_name, parameters, dependencies)` — merges candle requirements into the shared `dependencies` hash; default implementation is OHLC-style: `[fn_name, interval] => max(offset, 1)`; moving-average indicators override this
  - `editor_metadata` — returns `nil` by default; subclasses return `{ label:, snippet:, documentation: }` to appear in Monaco autocomplete

### Registry (`registry.rb`)
- **Auto-discovers** indicator classes by scanning `app/domain/trading_engine/technical_indicators/` directory
- `.names` — returns list of indicator names (excludes base.rb, registry.rb)
- `.class_for(name)` — looks up class with namespace safety via `const_get`
- `.include?(name)` / `.reload!`
- `.editor_suggestions` — collects `editor_metadata` from every indicator class that responds to it; returns an array of `{ label:, snippet:, documentation: }` hashes used by the Monaco editor autocomplete

### Built-in Indicators

| Indicator | File | Signature | Returns |
|-----------|------|-----------|---------|
| `close` | `close.rb` | `value(interval, offset=0)` | Candle close price |
| `open` | `open.rb` | `value(interval, offset=0)` | Candle open price |
| `high` | `high.rb` | `value(interval, offset=0)` | Candle high price |
| `low` | `low.rb` | `value(interval, offset=0)` | Candle low price |
| `ltp` | `ltp.rb` | `value()` | Live price from Redis (`ltp:{id}`), falls back to previous day close if market closed; returns `nil` if no candle data is available (Executor treats `nil` operands as `false`) |
| `entry_price` | `entry_price.rb` | `value()` | Entry order average price for the instrument. Reads from `context[:entry_prices]`, which is populated by `ScanExitRuleJob` from entry orders with `filled_quantity > 0` (covers both fully completed and partially-filled-then-cancelled orders). **Only allowed in exit rules.** Returns `nil` if no matching entry order is found; Executor treats `nil` operands as `false`. |
| `current_time` | `current_time.rb` | `value()` | `Time.now` |
| `parse_time` | `parse_time.rb` | `value(hour, minute, second=0)` | `Time.now.change(hour:, minute:, second:)`; raises `ArgumentError` if any value is out of range (hour 0-23, minute 0-59, second 0-59) |
| `sma` | `sma.rb` | `value(interval, period)` | Simple Moving Average of close prices over the most recent `period` candles |
| `ema` | `ema.rb` | `value(interval, period)` | Exponential Moving Average; seeds with SMA of oldest `period` candles then applies EMA formula over the next `period` candles (loads `2×period` candles for warm-up) |
| `rsi` | `rsi.rb` | `value(interval, period)` | Relative Strength Index (0-100) via Wilder smoothing; loads `2×period` candles |
| `macd` | `macd.rb` | `value(interval, fast=12, slow=26)` | MACD line (fast EMA − slow EMA); loads `2×slow` candles |
| `atr` | `atr.rb` | `value(interval, period=14)` | Average True Range via Wilder smoothing; loads `2×period` candles |
| `adx` | `adx.rb` | `value(interval, period=14)` | Average Directional Index (0-100, above 25 = strong trend); loads `3×period` candles |
| `vwap` | `vwap.rb` | `value(interval)` | Volume Weighted Average Price over all loaded session candles; raises if total volume is zero |
| `vwma` | `vwma.rb` | `value(interval, period)` | Volume-Weighted Moving Average over the most recent `period` candles |
| `volume` | `volume.rb` | `value(interval, candle_number=0)` | Volume of candle at given offset |
| `stoch_k` | `stoch_k.rb` | `value(interval, period=14)` | Stochastic %K — momentum relative to recent high/low range (0-100); requires `period` candles |
| `pivot` | `pivot.rb` | `value(interval)` | Classic Pivot Point — `(high + low + close) / 3` of the previous candle (offset 1) |
| `pivot_r1` | `pivot_r1.rb` | `value(interval)` | Pivot Resistance 1 — `2×pivot − low` of the previous candle |
| `pivot_s1` | `pivot_s1.rb` | `value(interval)` | Pivot Support 1 — `2×pivot − high` of the previous candle |

**Note**: `current_time` and `parse_time` do NOT inherit from Base — they don't need instrument data. They still define `compute_dependency` and `editor_metadata` as standalone class methods so the Compiler and Monaco editor treat them identically to Base subclasses (duck typing via `respond_to?`).

**Moving average notes:**
- Both `sma` and `ema` compute over **close prices** of the most recent candles starting from offset 0
- `sma(interval, period)` requires at least `period` candles; `compute_dependency` registers `max_offset = period - 1`
- `ema(interval, period)` requires `2×period` candles for warm-up; `compute_dependency` registers `max_offset = (period * 2) - 1`
- Both raise `IndexError` if insufficient candles are available

**Oscillator / volatility notes:**
- `rsi(interval, period)` — seeds with SMA of gains/losses over `period` deltas, then applies Wilder's SMMA; requires `2×period` candles
- `macd(interval, fast, slow)` — requires `fast < slow`; loads `2×slow` candles; `compute_dependency` uses `(slow * 2) - 1`
- `atr(interval, period)` — Wilder's SMMA over True Range; loads `2×period` candles
- `adx(interval, period)` — three-pass Wilder smoothing over TR/+DM/-DM; loads `3×period` candles; `compute_dependency` registers `(period * 3) - 1`
- `stoch_k(interval, period)` — uses the most recent `period` candles; `compute_dependency` registers `period - 1`

**Volume / pivot notes:**
- `vwap` loads up to 75 candles for 5minute, 25 for 15minute, 2 for day; raises `ArgumentError` if total volume is zero
- `vwma(interval, period)` — same candle requirement as `sma`; raises if total volume is zero
- `pivot`, `pivot_r1`, `pivot_s1` — all use offset 1 (previous candle); `compute_dependency` registers `max_offset = 1`

### Adding New Indicators
1. Create a class in `app/domain/trading_engine/technical_indicators/` inheriting from `TradingEngine::TechnicalIndicators::Base`
2. Implement `value(*args)` instance method
3. Override `self.compute_dependency(fn_name, parameters, dependencies)` if the indicator needs a different candle-loading strategy than the OHLC default (e.g. period-based indicators like SMA/EMA)
4. Override `self.editor_metadata` to return `{ label:, snippet:, documentation: }` — this makes the indicator appear in Monaco autocomplete automatically
5. It will be auto-discovered by the Registry (no other registration needed)

## Specs

| Area | File |
|------|------|
| Parser | `spec/domain/trading_engine/rules/parser_spec.rb` |
| Validator | `spec/domain/trading_engine/rules/validator_spec.rb` |
| Compiler | `spec/domain/trading_engine/rules/compiler_spec.rb` |
| Executor | `spec/domain/trading_engine/rules/executor_spec.rb` |
| Humanizer | `spec/domain/trading_engine/rules/humanizer_spec.rb` |
| ValidationError | `spec/domain/trading_engine/rules/validation_error_spec.rb` |
| Evaluation | `spec/domain/trading_engine/rules/evaluation_spec.rb` |
| Base indicator | `spec/domain/trading_engine/technical_indicators/base_spec.rb` |
| Registry | `spec/domain/trading_engine/technical_indicators/registry_spec.rb` |
| Close | `spec/domain/trading_engine/technical_indicators/close_spec.rb` |
| Open | `spec/domain/trading_engine/technical_indicators/open_spec.rb` |
| High | `spec/domain/trading_engine/technical_indicators/high_spec.rb` |
| Low | `spec/domain/trading_engine/technical_indicators/low_spec.rb` |
| LTP | `spec/domain/trading_engine/technical_indicators/ltp_spec.rb` |
| EntryPrice | `spec/domain/trading_engine/technical_indicators/entry_price_spec.rb` |
| CurrentTime | `spec/domain/trading_engine/technical_indicators/current_time_spec.rb` |
| ParseTime | `spec/domain/trading_engine/technical_indicators/parse_time_spec.rb` |
| SMA | `spec/domain/trading_engine/technical_indicators/sma_spec.rb` |
| EMA | `spec/domain/trading_engine/technical_indicators/ema_spec.rb` |
| RSI | `spec/domain/trading_engine/technical_indicators/rsi_spec.rb` |
| MACD | `spec/domain/trading_engine/technical_indicators/macd_spec.rb` |
| ATR | `spec/domain/trading_engine/technical_indicators/atr_spec.rb` |
| ADX | `spec/domain/trading_engine/technical_indicators/adx_spec.rb` |
| VWAP | `spec/domain/trading_engine/technical_indicators/vwap_spec.rb` |
| VWMA | `spec/domain/trading_engine/technical_indicators/vwma_spec.rb` |
| Volume | `spec/domain/trading_engine/technical_indicators/volume_spec.rb` |
| StochK | `spec/domain/trading_engine/technical_indicators/stoch_k_spec.rb` |
| Pivot | `spec/domain/trading_engine/technical_indicators/pivot_spec.rb` |
| PivotR1 | `spec/domain/trading_engine/technical_indicators/pivot_r1_spec.rb` |
| PivotS1 | `spec/domain/trading_engine/technical_indicators/pivot_s1_spec.rb` |
| CandleLoader | `spec/domain/trading_engine/candle_loader_spec.rb` |

## Key Patterns

- **Ripper-based parsing**: Uses Ruby's built-in parser instead of eval, preventing code injection
- **Whitelist security**: Only allowed operators, functions, and intervals can be used — `SecurityError` raised for anything else; function whitelist is checked dynamically via `Registry.include?` to stay in sync after hot reloads
- **Safe lambda operator map**: Operators mapped to lambdas, not eval'd strings
- **Auto-discovery**: New indicators are automatically available just by adding a file
- **Self-describing indicators**: Each indicator class owns its candle dependency logic (`compute_dependency`) and Monaco editor metadata (`editor_metadata`) — adding a new indicator requires only one file, with zero changes to the Compiler or the editor JS
- **Batch evaluation**: Instruments processed in batches of 1500 to limit memory usage
- **Dependency extraction**: Compiler figures out what data is needed, CandleLoader loads only what's required
- **Short-circuit evaluation**: `&&`/`||` skip unnecessary right-side evaluation
- **Lazy branch evaluation**: in conditionals, only the taken branch is evaluated
