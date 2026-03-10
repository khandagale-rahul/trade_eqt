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
    ↓ CandleLoader (SQL + Redis → candle data)
Candle Data per instrument
    ↓ Executor (walks plan tree, evaluates per instrument)
Array of matched instrument IDs
```

## DSL Syntax

```ruby
# OHLC indicators: fn_name(interval, offset)
close('day', 1) > 100                    # Previous day close > 100
close('day', 0) > open('day', 0)         # Today's green candle
high('5min', 1) > high('5min', 2)        # Higher high on 5-min chart

# Live data indicators
ltp() > close('day', 1)                  # Last traded price above previous close

# Time-based indicators
current_time() > parse_time(9, 30)       # After 9:30 AM

# Math operations
close('day', 0) + open('day', 0) > 200

# Logical operators
close('day', 0) > 100 && ltp() > close('day', 1)
close('day', 0) > 100 || close('day', 0) < 50
```

**Allowed operators**: `<`, `>`, `<=`, `>=`, `==`, `!=`, `&&`, `||`, `+`, `-`, `*`, `/`, `%`

**Allowed intervals**: `day`, `5min`, `15min`, `30min`, `hour`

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
```

**Constraints:**
- Each branch body must contain exactly **one** expression — multiple expressions in a branch raise a parse error
- The condition must be a comparison or logical expression (`<`, `>`, `<=`, `>=`, `==`, `!=`, `&&`, `||`) — arithmetic expressions (e.g. `ltp() + 100`) fail validation

## Services

### Rules::Parser (`app/services/rules/parser.rb`)
- **Entry**: `.parse(expression)` (class method)
- Uses Ruby's `Ripper` for AST generation from S-expressions
- Recursively traverses tree, producing nested hashes:
  - Binary ops: `{ op: '>', left: {...}, right: {...} }`
  - Functions: `{ fn: 'close', parameters: ['day', 1] }`
  - Conditionals: `{ type: :if, condition: {...}, true_branch: {...}, false_branch: {...} | nil }`
  - Literals: raw Numeric values
- `elsif` nodes share the same structure as `if` and are nested as the `false_branch` of the parent
- Each branch body must contain exactly one expression — raises `RuntimeError` if multiple expressions are found
- Tracks `@max_candles_to_load` for each indicator function

### Rules::Validator (`app/services/rules/validator.rb`)
- **Entry**: `.call(ast)` (returns true or raises `Rules::ValidationError`)
- Validates:
  - Root must be a boolean expression (comparison/logical operator) or a conditional (`type: :if`)
  - Operators must be in whitelist
  - Function names must exist in `TechnicalIndicators::Registry.names`
  - Argument count must match method parameter range
  - Intervals must be in allowed list
  - Conditional condition must use a boolean operator (`< > <= >= == != && ||`) — arithmetic conditions are rejected
  - All branches (condition, true_branch, false_branch) are validated recursively
- Raises `Rules::ValidationError` on any failure

### Rules::Compiler (`app/services/rules/compiler.rb`)
- **Entry**: `.call(ast)` (class method)
- Transforms AST into execution plan with `:type` (binary/indicator/conditional)
  - `{ type: :conditional, condition: {...}, true_branch: {...}, false_branch: {...} | nil }`
- Extracts dependencies: `{ [fn_name, interval] => max_offset }`
  - Traverses all branches of conditionals so dependencies from every branch are collected
  - Used by `CandleLoader` to know what data to load
  - Default dependency if no params: `["close", "day"] => 1`

### Rules::Executor (`app/services/rules/executor.rb`)
- **Entry**: `.call(plan:, instrument_id:, data:)` (class method)
- Walks compiled plan tree recursively
- Uses `OPERATOR_MAP` with safe lambda mappings (no eval)
- **Short-circuit evaluation**: `&&` returns false early, `||` returns true early
- **Conditional evaluation**: evaluates `condition`; takes `true_branch` if truthy, `false_branch` if present, otherwise returns `false`
- Only the taken branch is evaluated (the other branch is never executed)
- Resolves indicators via `TechnicalIndicators::Registry.class_for()`
- Uses indicator_cache in context for performance
- Raises `SecurityError` on invalid operator or unknown indicator

### Rules::ValidationError (`app/services/rules/validation_error.rb`)
- Custom exception: `Rules::ValidationError < StandardError`

### RuleEvaluationService (`app/services/rule_evaluation_service.rb`)
- **Entry**: `.call` (instance method, returns Array of matched instrument IDs)
- **Orchestrator** — ties the full pipeline together:
  1. Parse → Validate → Compile
  2. Load candle data via `MarketData::CandleLoader` with compiled dependencies
  3. Evaluate per instrument in batches of 1500
  4. Return array of matching instrument IDs
- Catches per-instrument errors and reports to Sentry

## Technical Indicators (`app/services/technical_indicators/`)

### Base Class (`base.rb`)
- Constructor: `initialize(instrument_id:, data:, context: {})`
- Abstract method: `value(*args)` — subclasses must implement
- Helpers:
  - `normalize_interval(interval)` / `normalize_offset(offset)`
  - `candles(interval)` — array for interval, raises KeyError if missing
  - `candle_at(interval, offset)` — specific candle, raises IndexError if missing
  - `cache_fetch(key)` — memoizes with `instrument_id:key` to prevent cross-instrument pollution

### Registry (`registry.rb`)
- **Auto-discovers** indicator classes by scanning `app/services/technical_indicators/` directory
- `.names` — returns list of indicator names (excludes base.rb, registry.rb)
- `.class_for(name)` — looks up class with namespace safety via `const_get`
- `.include?(name)` / `.reload!`

### Built-in Indicators

| Indicator | File | Signature | Returns |
|-----------|------|-----------|---------|
| `close` | `close.rb` | `value(interval, offset=0)` | Candle close price |
| `open` | `open.rb` | `value(interval, offset=0)` | Candle open price |
| `high` | `high.rb` | `value(interval, offset=0)` | Candle high price |
| `low` | `low.rb` | `value(interval, offset=0)` | Candle low price |
| `ltp` | `ltp.rb` | `value()` | Live price from Redis (`ltp:{id}`), falls back to previous day close if market closed |
| `current_time` | `current_time.rb` | `value()` | `Time.now` |
| `parse_time` | `parse_time.rb` | `value(hour, minute, second=0)` | `Time.now.change(hour:, minute:, second:)` |

**Note**: `current_time` and `parse_time` do NOT inherit from Base — they don't need instrument data.

### Adding New Indicators
1. Create a class in `app/services/technical_indicators/` inheriting from `Base`
2. Implement `value(*args)` method
3. It will be auto-discovered by the Registry (no registration needed)

## Specs

| Area | File |
|------|------|
| Parser | `spec/domain/trading_engine/rules/parser_spec.rb` |
| Validator | `spec/domain/trading_engine/rules/validator_spec.rb` |
| Compiler | `spec/domain/trading_engine/rules/compiler_spec.rb` |
| Executor | `spec/domain/trading_engine/rules/executor_spec.rb` |
| Humanizer | `spec/domain/trading_engine/rules/humanizer_spec.rb` |
| ValidationError | `spec/domain/trading_engine/rules/validation_error_spec.rb` |
| Evaluation (integration) | `spec/domain/trading_engine/rules/evaluation_spec.rb` |
| Base indicator | `spec/services/technical_indicators/base_spec.rb` |
| Registry | `spec/services/technical_indicators/registry_spec.rb` |
| Close | `spec/services/technical_indicators/close_spec.rb` |
| Open | `spec/services/technical_indicators/open_spec.rb` |
| High | `spec/services/technical_indicators/high_spec.rb` |
| Low | `spec/services/technical_indicators/low_spec.rb` |
| LTP | `spec/services/technical_indicators/ltp_spec.rb` |
| CurrentTime | `spec/services/technical_indicators/current_time_spec.rb` |
| ParseTime | `spec/services/technical_indicators/parse_time_spec.rb` |
| CandleLoader | `spec/services/market_data/candle_loader_service_spec.rb` |

## Key Patterns

- **Ripper-based parsing**: Uses Ruby's built-in parser instead of eval, preventing code injection
- **Whitelist security**: Only allowed operators, functions, and intervals can be used — `SecurityError` raised for anything else
- **Safe lambda operator map**: Operators mapped to lambdas, not eval'd strings
- **Auto-discovery**: New indicators are automatically available just by adding a file
- **Batch evaluation**: Instruments processed in batches of 1500 to limit memory usage
- **Dependency extraction**: Compiler figures out what data is needed, CandleLoader loads only what's required
- **Short-circuit evaluation**: `&&`/`||` skip unnecessary right-side evaluation
- **Lazy branch evaluation**: in conditionals, only the taken branch is evaluated
