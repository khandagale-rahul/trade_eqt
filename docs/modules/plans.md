# Plans & Subscriptions Module

Covers pricing tiers, subscription lifecycle, and feature gating based on a user's current plan.

---

## Overview

Three plans exist: **Free**, **Pro**, and **Enterprise**. Every user gets a free subscription automatically on registration. Enterprise is admin-assigned only (no self-service).

| Plan | Price | max_strategies | max_screeners |
|------|-------|----------------|---------------|
| Free | ₹0 | 1 | 1 |
| Pro | ₹499/month | 10 | 10 |
| Enterprise | Custom | Unlimited | Unlimited |

---

## Models

### `Plan` (`app/models/plan.rb`)

Stores plan definitions as DB records (3 rows). Key columns:

| Column | Type | Notes |
|--------|------|-------|
| `slug` | string, unique | Stable code identifier: `"free"`, `"pro"`, `"enterprise"` |
| `price` | decimal(10,2) | GST-exclusive price; `0` for free and enterprise (custom billing) |
| `billing_interval` | string | `"month"`, `"year"`, `"custom"` |
| `max_strategies` | integer | `-1` means unlimited |
| `max_screeners` | integer | `-1` means unlimited |
| `sort_order` | integer | Pricing page display order |
| `features` | jsonb | Array of feature description strings shown on the pricing page |
| `active` | boolean | Soft-disable a plan without deleting it |

**Key methods:**

```ruby
Plan.free                   # find_by!(slug: "free") — raises if not seeded
plan.unlimited_strategies?  # max_strategies == -1
plan.unlimited_screeners?   # max_screeners == -1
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
  current_subscription&.plan || Plan.find_by(slug: "free")
end
```

Falls back to the free plan record if no active subscription is found (defensive; shouldn't occur in production after seeding).

### `after_create :assign_free_plan`

Creates a free `active` subscription for every new user. Skips silently if the free plan row doesn't exist (safe in test environments where plans aren't seeded).

---

## Feature Gating — `Plannable` Concern

`app/models/concerns/plannable.rb` — included in `User`.

```ruby
user.can_create_strategy?     # false when strategy count >= plan.max_strategies
user.can_create_screener?     # false when screener count >= plan.max_screeners
user.on_free_plan?            # current_plan.slug == "free"
user.on_plan?(:pro)           # current_plan.slug == "pro"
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

No automated self-service yet. Manual process via Rails console:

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
create(:plan, :pro)
create(:plan, :enterprise)

create(:subscription)               # active, on free plan
create(:subscription, :trialing)
create(:subscription, :expired)
create(:subscription, :cancelled)

create(:user)                  # auto-gets free subscription (factory ensures free plan exists)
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
