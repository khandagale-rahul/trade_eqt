# Screeners Module

User-defined instrument filters using the Rules DSL. Screeners identify instruments matching specific technical/fundamental criteria and can be linked to strategies for automated scanning.

## Model

### Screener (`app/models/screener.rb`)
- **Columns**: name, description, raw_rules (text), status, user_id
- **Associations**:
  - `belongs_to :user`
  - `has_one :rule_execution` (as: :source, polymorphic, dependent: :destroy)
  - `has_many :rule_executions_instruments` (through: :rule_execution)
  - `has_many :instruments` (through: :rule_executions_instruments)
- **Validations**: Custom `validate :validate_raw_rules`
  - Parses via `Rules::Parser.parse` and validates via `Rules::Validator.call`
  - On failure: adds error "Defined rules are are not following Guidelines"
- **No enums, callbacks, or AASM**

## Controller

### ScreenersController (`app/controllers/screeners_controller.rb`)
- **Filter**: `require_non_admin` (authorization)
- **Actions**: index, new, create, edit, update, destroy, scan
- **Create flow**:
  1. Creates screener with user params
  2. Calls `evaluate_rule` → runs `RuleEvaluationService` against `Instrument.available_for_trading`
  3. Creates `RuleExecution` record with `executed_raw_rule` and `execution_time_in_seconds`
  4. Bulk inserts matched instruments into `RuleExecutions::Instrument`
- **Update flow**: If not "active", destroys existing rule_execution; otherwise re-evaluates
- **Scan action**: Manual re-scan — calls `evaluate_rule` on demand
- **Permitted params**: name, status, raw_rules

## Connection to Strategies

Strategies with `pre_scan_type = "screener_based"` link to a Screener:

- Strategy `belongs_to :screener, optional: true`
- Strategy requires `screener_id` and `run_screener_at` when screener_based
- `strategy.instruments_to_scan` returns screener's matched instruments (filtered by `available_for_trading`)
- Screener results feed into `ScanEntryRuleJob` as the instrument set to evaluate entry rules against

See [strategies.md](strategies.md) for full integration details.

## Views

- `app/views/screeners/index.html.haml` — numbered list of screeners; each card shows name (links to edit), created date, description (truncated to 80 chars), and last scan summary (stocks matched, execution time, scan date); empty state shows placeholder icon
- `app/views/screeners/new.html.haml` — simple wrapper rendering `_form` partial with a "Back to Screeners" link
- `app/views/screeners/edit.html.haml` — renders `_form` partial; below the form shows scan results: OHLCV table (Name, Symbol, Open, High, Low, Close — last day candle) for matched instruments in a scrollable container (`max-height: 50vh`); columns Open/High/Low/Close hidden on mobile; empty state prompts user to run a scan
- `app/views/screeners/_form.haml` — two-column layout: left (name + description fields), right (Monaco editor for `raw_rules` via `monaco-editor` Stimulus controller with validation URL and indicator auto-suggestions); action buttons: Save, Cancel, and Scan (submit with `value: "Scan"` to trigger immediate evaluation)
- `app/views/screeners/_screener.html.haml` — minimal partial, renders a `div` with `dom_id(screener)` (used for Turbo frame targeting)

## Specs

| Area | File |
|------|------|
| Model | `spec/models/screener_spec.rb` |

Tests: associations (user, rule_execution, instruments), raw_rules validation with mocked Parser/Validator, valid and invalid scenarios.

**Note**: No dedicated service specs — rule evaluation logic lives in the controller's `evaluate_rule` private method, which delegates to `RuleEvaluationService`.

## Key Patterns

- **Polymorphic rule execution**: `RuleExecution` uses `source` polymorphic association — a screener is one possible source (strategies are another)
- **Immediate evaluation**: Screener rules are evaluated synchronously on create/update/scan (not via background job)
- **Result storage**: Matched instruments are stored as `RuleExecutions::Instrument` join records, allowing quick lookups without re-evaluation
- **DSL validation on save**: `raw_rules` is validated through the full Parser → Validator pipeline before persisting
