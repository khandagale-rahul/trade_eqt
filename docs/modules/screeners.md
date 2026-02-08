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

- `app/views/screeners/index.html.haml` — lists user's screeners
- `app/views/screeners/show.html.haml` — screener details and matched instruments
- `app/views/screeners/new.html.haml` / `edit.html.haml` — create/edit forms
- `app/views/screeners/_form.haml` — form partial
- `app/views/screeners/_raw_rules.html.haml` — rules input partial
- `app/views/screeners/_screener.html.haml` — list item partial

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
