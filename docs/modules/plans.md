# Plans & Subscriptions Module

Covers pricing tiers, subscription lifecycle, and feature gating based on a user's current plan.

---

## Overview

Five plans exist: **Free**, **Paper**, **Pro**, **Pro +**, and **Enterprise**. Every user gets a free subscription automatically on registration. Paper is a simulation-only paid plan. Enterprise is admin-assigned only (no self-service).

| Plan | Price | max_strategies | max_live_strategies | max_simulation_strategies | max_screeners | max_screener_scans / interval |
|------|-------|----------------|---------------------|---------------------------|---------------|-------------------------------|
| Free | ₹0 | 1 | 1 | 1 | 1 | 5 / 60 min |
| Paper | ₹100/month | 10 | 0 | 10 | 1 | 10 / 60 min |
| Pro | ₹149/month | 5 | 3 | 5 | 5 | 25 / 60 min |
| Pro + | ₹249/month | 10 | 5 | 10 | 10 | 50 / 60 min |
| Enterprise | Custom | Unlimited | Unlimited | Unlimited | Unlimited | Unlimited |

---

## Models

### `Plan` (`app/models/plan.rb`)

Stores plan definitions as DB records (3 rows). Key columns:

| Column | Type | Notes |
|--------|------|-------|
| `slug` | string, unique | Stable code identifier: `"free"`, `"pro"`, `"pro plus"`, `"enterprise"` |
| `price` | decimal(10,2) | GST-exclusive price; `0` for free and enterprise (custom billing) |
| `billing_interval` | string | `"month"`, `"year"`, `"custom"` |
| `max_strategies` | integer | Total cap (live + simulation combined); `-1` = unlimited |
| `max_live_strategies` | integer | Cap on strategies in `live` status; `-1` = unlimited |
| `max_simulation_strategies` | integer | Cap on strategies in `simulation` status; `-1` = unlimited |
| `max_screeners` | integer | `-1` = unlimited |
| `max_api_configurations` | integer | Broker API config limit; `-1` = unlimited |
| `max_orders_per_day` | integer | Daily order placement cap; `-1` = unlimited |
| `historical_data_days` | integer | Days of historical candle data accessible; `-1` = unlimited |
| `max_screener_scans` | integer | Screener scan count cap within the interval; `-1` = unlimited |
| `max_screener_scan_interval` | integer | Rolling window in minutes for the scan count cap |
| `notifications_enabled` | boolean | Master toggle for all notifications |
| `telegram_notifications_enabled` | boolean | Telegram channel toggle |
| `email_notifications_enabled` | boolean | Email channel toggle |
| `push_notifications_enabled` | boolean | Push notification channel toggle |
| `sort_order` | integer | Pricing page display order |
| `active` | boolean | Soft-disable a plan without deleting it |

**Key methods:**

```ruby
Plan.free                          # find_by!(slug: "free") — raises if not seeded
plan.unlimited_strategies?         # max_strategies == -1
plan.unlimited_live_strategies?    # max_live_strategies == -1
plan.unlimited_simulation_strategies? # max_simulation_strategies == -1
plan.unlimited_screeners?          # max_screeners == -1
plan.unlimited_api_configurations? # max_api_configurations == -1
plan.unlimited_orders_per_day?     # max_orders_per_day == -1
plan.unlimited_historical_data?    # historical_data_days == -1
plan.unlimited_screener_scans?     # max_screener_scans == -1
```

**Scopes:** `Plan.active`, `Plan.ordered`

### `Subscription` (`app/models/subscription.rb`)

Tracks a user's plan membership. Each plan change creates a new row; old rows are preserved as history.

| Column | Type | Notes |
|--------|------|-------|
| `user_id` | FK | |
| `plan_id` | FK | |
| `status` | integer enum | `active(0)`, `trialing(1)`, `expired(2)`, `cancelled(3)` |
| `started_at` | datetime | |
| `expires_at` | datetime, nullable | `nil` = never expires (free plan) |
| `cancelled_at` | datetime, nullable | Set when status → cancelled |
| `cancellation_reason` | string, nullable | |
| `razorpay_subscription_id` | string, nullable | Reserved for future payment integration |

**Scope:** `Subscription.current` → `where(status: [:active, :trialing])`

---

## User Integration

### Associations on `User`

```ruby
has_many :subscriptions, dependent: :destroy
has_one :current_subscription, -> { current.order(created_at: :desc) }, class_name: "Subscription"
```

### `current_plan`

```ruby
def current_plan
  @current_plan ||= current_subscription&.plan || Plan.free
end
```

Memoized per request. Falls back to the free plan if no active subscription is found.

### `after_create :assign_free_plan`

Creates a free `active` subscription for every new user. Skips silently if the free plan row doesn't exist (safe in test environments where plans aren't seeded).

---

## Feature Gating — `Plannable` Concern

`app/models/concerns/plannable.rb` — included in `User`.

```ruby
user.can_create_strategy?              # false when total strategy count >= plan.max_strategies
user.can_create_live_strategy?         # false when live strategy count >= plan.max_live_strategies
user.can_create_simulation_strategy?   # false when simulation strategy count >= plan.max_simulation_strategies
user.can_create_screener?              # false when screener count >= plan.max_screeners
user.can_create_api_configuration?     # false when api_configurations count >= plan.max_api_configurations
user.can_scan_screener?                # false when scans in last max_screener_scan_interval minutes >= max_screener_scans
user.can_place_order_today?            # false when today's order count >= plan.max_orders_per_day
user.historical_data_days              # delegates to plan.historical_data_days
user.telegram_notifications_enabled?   # delegates to plan.telegram_notifications_enabled
user.email_notifications_enabled?      # delegates to plan.email_notifications_enabled
user.push_notifications_enabled?       # delegates to plan.push_notifications_enabled
user.on_free_plan?                     # current_plan.slug == "free"
user.on_plan?(:pro)                    # current_plan.slug == "pro"
```

Unlimited plans (`max_strategies == -1`) always return `true` from the `can_create_*?` methods.

---

## Seeds

Plans are seeded via `db/seeds.rb` using `find_or_create_by!(slug:)` — idempotent, safe to run multiple times.

```bash
bin/rails db:seed
```

The seed also backfills free subscriptions for any existing users who don't have one:

```ruby
User.left_joins(:subscriptions).where(subscriptions: { id: nil }).find_each do |u|
  u.subscriptions.create!(plan: free_plan, status: :active, started_at: u.created_at)
end
```

---

## Plan Changes (Upgrades / Downgrades)

### Admin UI

Admins can update a user's subscription directly from the user edit page (`/admin/users/:id/edit`). The form shows the current subscription (plan name, status, start/expiry dates) and provides fields to update plan, status, `started_at`, and `expires_at`.

- If the user has an active subscription, it is updated in place.
- If no active subscription exists, a new one is created.
- Invalid subscription params surface as a flash alert without losing the user field changes.

### Rails Console (manual fallback)

```ruby
user = User.find_by(email_address: "user@example.com")
pro  = Plan.find_by!(slug: "pro")

# Cancel current subscription
user.current_subscription.update!(status: :cancelled, cancelled_at: Time.current, cancellation_reason: "Upgraded to Pro")

# Create new subscription
user.subscriptions.create!(plan: pro, status: :active, started_at: Time.current, expires_at: 1.month.from_now)
```

A `Subscriptions::ChangePlanService` will encapsulate this logic when payment integration is added.

---

## Test Factories

```ruby
create(:plan)              # free plan (default)
create(:plan, :paper)
create(:plan, :pro)
create(:plan, :enterprise)

create(:subscription)               # active, on free plan
create(:subscription, :trialing)
create(:subscription, :expired)
create(:subscription, :cancelled)

create(:user)                  # auto-gets free subscription (factory ensures free plan exists)
create(:user, :paper_plan)     # user with active paper (simulation) subscription
create(:user, :pro_plan)       # user with active pro subscription
create(:user, :enterprise_plan)
```

The user factory's `before(:create)` hook uses `find_or_create_by!` to ensure the free plan exists before creating any user, so plan-unrelated tests don't need to set up plans manually.

---

## Key Files

| File | Purpose |
|------|---------|
| `app/models/plan.rb` | Plan model |
| `app/models/subscription.rb` | Subscription model |
| `app/models/concerns/plannable.rb` | Feature gating concern on User |
| `app/models/user.rb` | `current_plan`, `assign_free_plan`, associations |
| `db/migrate/20260321152658_create_plans_and_subscriptions.rb` | Schema migration |
| `db/seeds.rb` | Plan seed data + existing-user backfill |
| `spec/models/plan_spec.rb` | Plan model specs |
| `spec/models/subscription_spec.rb` | Subscription model specs |
| `spec/models/concerns/plannable_spec.rb` | Feature gating specs |
| `spec/factories/plans.rb` | Plan factory |
| `spec/factories/subscriptions.rb` | Subscription factory |
