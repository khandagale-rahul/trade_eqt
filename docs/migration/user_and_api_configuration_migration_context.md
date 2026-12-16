# User & ApiConfiguration Migration Context

This document collects every file involved in the `User` and `ApiConfiguration` models plus their controllers (public, user-facing, and admin). Skip view/template files — those are not included here.

---

## 1. Models

### `app/models/user.rb`
- Core user record. `has_secure_password`, Google OAuth support, Telegram connect, email verification token.
- Includes: `PublicIdentifiable`, `Plannable`, `DisposableEmailBlockable`
- Associations: `sessions`, `api_configurations`, `screeners`, `strategies`, `notifications`, `orders`, `subscriptions`, `backtests`
- `after_create :assign_free_plan` — auto-creates a free-plan subscription on signup.
- Class method `find_or_create_from_oauth(auth)` for Google OAuth sign-in/creation.

### `app/models/api_configuration.rb`
- Broker API credentials record (currently only `zerodha`).
- Includes: `PublicIdentifiable`
- `encrypts :api_key`, `encrypts :api_secret`, `encrypts :access_token`
- Scopes: `.active` (valid token + authorized), `.for_admin` (admin users only)
- Methods: `oauth_authorized?`, `token_expired?`, `requires_reauthorization?`, `oauth_status`, `oauth_status_badge_class`, `generate_redirect_url`, `generate_postback_url`

### `app/models/session.rb`
```ruby
class Session < ApplicationRecord
  belongs_to :user
end
```

### `app/models/current.rb`
```ruby
class Current < ActiveSupport::CurrentAttributes
  attribute :session
  delegate :user, to: :session, allow_nil: true
end
```

### `app/models/plan.rb`
- Pricing tier. Fields: `name`, `slug`, `price`, `max_*` limits (all int, `-1` = unlimited).
- `Plan.free` → `find_by!(slug: "free")`
- `unlimited_*?` helpers return true when the corresponding `max_*` is -1.

### `app/models/subscription.rb`
- Links a user to a plan. Enum `status`: `active: 0, trialing: 1, expired: 2, cancelled: 3`.
- Scope `.current` → active or trialing subscriptions.

---

## 2. Model Concerns

### `app/models/concerns/public_identifiable.rb`
- `after_initialize :generate_public_uid` — 16-char hex token stored in `public_uid`.
- `to_param` returns `public_uid` (URL-safe, not the integer PK).
- `find_by_public_uid!(uid)` class method.

### `app/models/concerns/plannable.rb`
- Mixed into `User`. Gates feature creation against plan limits:
  - `can_create_api_configuration?`, `can_create_strategy?`, `can_create_screener?`, etc.
- Reads `current_plan` (derived from active subscription or `Plan.free` fallback).

### `app/models/concerns/disposable_email_blockable.rb`
- Mixed into `User`. Validates email domain against blocklist at `config/disposable_email_domains.yml`.

---

## 3. Controllers

### `app/controllers/application_controller.rb`
Base for all authenticated controllers. Includes `Authentication`, `Authorization`, `PageVisitTrackable`. Defines `current_user` and `record_not_found`.

### `app/controllers/public_controller.rb`
Base for all unauthenticated (public) controllers. Inherits `ActionController::Base`, includes `Authentication` + `PageVisitTrackable`, calls `allow_unauthenticated_access`, uses `public` layout.

### Controller Concerns

**`app/controllers/concerns/authentication.rb`**
- `before_action :require_authentication` (skip-able via `allow_unauthenticated_access`).
- Session stored in signed cookie `:session_id`.
- `start_new_session_for(user)`, `terminate_session`, `resume_session`, `after_authentication_url`.
- Inactive users are terminated immediately on resume.

**`app/controllers/concerns/authorization.rb`**
- `require_admin` / `require_non_admin` class-level macros → `authorize_admin!` / `authorize_non_admin!`.

**`app/controllers/concerns/page_visit_trackable.rb`**
- `after_action :track_page_visit` — async-fires `PageVisits::TrackJob` for GET requests (skips admin/sidekiq/etc. prefixes).

---

### Public Controllers (unauthenticated)

**`app/controllers/sessions_controller.rb`**
- `new`/`create` (login): Authenticates with `User.authenticate_by`, checks `active?` and `email_verified?`, then `start_new_session_for`.
- `destroy` (logout): Calls `terminate_session`.

**`app/controllers/oauth_callbacks_controller.rb`**
- `create`: Handles Google OAuth callback. Two modes — link Google to existing session (`session[:google_link]`) or sign in/create new user.
- `failure`: Redirects back with alert.
- Calls `User.find_or_create_from_oauth(auth)`, handles `User::EmailPasswordAccountExists`.

**`app/controllers/public/registrations_controller.rb`**
- `new`/`create`: Create new user, send `RegistrationsMailer.verify_email`.
- `verify`: Validate email verification token, mark `email_verified: true`, start session.
- `resend_verification`: Re-send verification email.
- Rate-limited: 10 requests/hour on `create` and `resend_verification`.

**`app/controllers/public/passwords_controller.rb`**
- `new`/`create`: Send password reset email (`PasswordsMailer.reset`). Silently skips OAuth-only users.
- `edit`/`update`: Validate reset token (`find_by_password_reset_token!`), update password, destroy all sessions.
- Rate-limited: 10 requests/3 minutes on `create`.

**`app/controllers/public/home_controller.rb`**
- `index`: Redirect to dashboard if already authenticated.
- `pricing`: Load active plans ordered by `sort_order`.

---

### Authenticated User Controllers

**`app/controllers/settings_controller.rb`**
- `require_non_admin`
- `show`: Renders settings tabs — profile, notification, linked_accounts, broker. Loads `@api_configurations` for broker tab.
- `update`: Profile update, password change (verifies current password, blocked for OAuth users).
- `connect_telegram` / `disconnect_telegram`: Generate connect token / clear telegram fields.
- `connect_google` / `disconnect_google`: OAuth linking via OmniAuth redirect / clear provider+uid.

**`app/controllers/api_configurations_controller.rb`**
- `require_non_admin`
- `new`/`create`: Create broker config; enforces `can_create_api_configuration?` plan limit.
- `edit`/`update`: Update api_key/api_secret.
- `destroy`: Remove broker config.
- Scoped to `current_user.api_configurations`. Lookup by `public_uid`.

---

### Admin Controllers

**`app/controllers/admin/users_controller.rb`**
- `require_admin`
- `index`/`new`/`create`/`edit`/`update`: Standard CRUD on non-admin users. `update` also handles subscription plan change via `handle_subscription_update`.
- `deactivate` / `activate`: Toggle `active` flag.

**`app/controllers/admin/api_configurations_controller.rb`**
- `require_admin`
- Same CRUD structure as the user-facing `ApiConfigurationsController` but scoped to `current_user` (admin) and redirects to `admin_setting_path`.

---

## 4. Mailers

**`app/mailers/registrations_mailer.rb`**
- `verify_email(user)` — sends verification link using `generate_token_for(:email_verification)`.

**`app/mailers/passwords_mailer.rb`**
- `reset(user)` — sends password reset link using Rails built-in `generate_token_for(:password_reset)`.

**`app/mailers/application_mailer.rb`**
- Base mailer. `default from: "from@example.com"`, layout `"mailer"`.

---

## 5. Database Schema (from `db/schema.rb`)

### `users`
| Column | Type | Notes |
|--------|------|-------|
| `id` | bigint PK | |
| `public_uid` | string(16) | unique, not null |
| `email_address` | string | unique, not null |
| `full_name` | string | not null |
| `password_digest` | string | nil for OAuth-only users |
| `provider` | string | `"google_oauth2"` or nil |
| `uid` | string | OAuth provider uid |
| `active` | boolean | default true |
| `admin` | boolean | default false |
| `email_verified` | boolean | default false |
| `telegram_chat_id` | string | |
| `telegram_connect_token` | string | unique |
| `telegram_notification_enabled` | boolean | default false |
| `created_at` / `updated_at` | datetime | |

Indexes: `email_address` (unique), `admin`, `public_uid` (unique), `telegram_connect_token` (unique), `(provider, uid)` (unique, partial where provider not null)

### `api_configurations`
| Column | Type | Notes |
|--------|------|-------|
| `id` | bigint PK | |
| `public_uid` | string(16) | unique, not null |
| `user_id` | bigint FK | not null |
| `api_name` | integer | enum: `zerodha: 1` |
| `api_key` | string | encrypted, not null |
| `api_secret` | string | encrypted, not null |
| `access_token` | string | encrypted |
| `oauth_authorized_at` | datetime | |
| `oauth_state` | string | |
| `token_expires_at` | datetime | |
| `created_at` / `updated_at` | datetime | |

Indexes: `api_name`, `public_uid` (unique), `user_id`, `(user_id, api_name)` (unique)

### `sessions`
| Column | Type |
|--------|------|
| `user_id` | bigint FK |
| `ip_address` | string |
| `user_agent` | string |
| `created_at` / `updated_at` | datetime |

### `plans`
| Column | Type | Notes |
|--------|------|-------|
| `slug` | string | unique identifier (`"free"`, `"paper"`, `"pro"`, `"enterprise"`) |
| `name` | string | |
| `price` | decimal(10,2) | |
| `billing_interval` | string | default `"month"` |
| `active` | boolean | default true |
| `sort_order` | integer | |
| `max_strategies` | integer | `-1` = unlimited |
| `max_live_strategies` | integer | |
| `max_simulation_strategies` | integer | |
| `max_screeners` | integer | |
| `max_api_configurations` | integer | |
| `max_orders_per_day` | integer | |
| `max_screener_scans` | integer | |
| `max_screener_scan_interval` | integer | minutes |
| `historical_data_days` | integer | |
| `telegram_notifications_enabled` | boolean | |
| `email_notifications_enabled` | boolean | |
| `push_notifications_enabled` | boolean | |

### `subscriptions`
| Column | Type | Notes |
|--------|------|-------|
| `user_id` | bigint FK | |
| `plan_id` | bigint FK | |
| `status` | integer | enum: `active:0, trialing:1, expired:2, cancelled:3` |
| `started_at` | datetime | not null |
| `expires_at` | datetime | |
| `cancelled_at` | datetime | |
| `cancellation_reason` | string | |
| `razorpay_subscription_id` | string | |

---

## 6. Routes (from `config/routes.rb`)

```ruby
# Session
resource :session                             # new/create/destroy

# OAuth
get/post "auth/:provider/callback" => "oauth_callbacks#create"
get      "auth/failure"            => "oauth_callbacks#failure"

# Settings (authenticated user)
resource :settings, only: [:show, :update] do
  post   :connect_telegram
  delete :disconnect_telegram
  get    :connect_google
  delete :disconnect_google
end

# Broker configs (authenticated user)
resources :api_configurations, except: [:index, :show]

# Public (unauthenticated)
scope module: :public do
  resources :registrations, only: [:new, :create] do
    collection do
      get  :verify
      post :resend_verification
    end
  end
  resources :passwords, param: :token, only: [:new, :create, :edit, :update]
end

root "public/home#index"
get "pricing", to: "public/home#pricing"

# Admin
namespace :admin do
  resources :api_configurations, except: [:index, :show]
  resources :users, except: [:show, :destroy] do
    member do
      patch :deactivate
      patch :activate
    end
  end
end
```

---

## 7. Specs & Factories

### `spec/factories/users.rb`
- Base factory: `email_address` (sequenced), `password: "ValidPassword123!"`, `full_name`, `active: true`, `email_verified: true`.
- `before(:create)`: ensures a free `Plan` exists.
- Traits: `:admin`, `:inactive`, `:unverified`, `:oauth`, `:paper_plan`, `:pro_plan`, `:enterprise_plan`.

### `spec/factories/api_configurations.rb`
- Base: `association :user, :admin`, `api_name: :zerodha`, sequenced `api_key`/`api_secret`, `oauth_authorized_at: nil`, `access_token: nil`.
- Traits: `:zerodha`, `:authorized`.

### `spec/models/user_spec.rb`
Covers: associations, validations (email format, normalization, password rules, telegram), admin deactivation guard, `oauth_user?`, `find_or_create_from_oauth`, OAuth password bypass, email verification token, Telegram token/URL helpers, `disconnect_google!`, `disconnect_telegram!`.

### `spec/models/api_configuration_spec.rb`
Covers: associations, enums, validations, encryption (via `attributes_before_type_cast`), `.active` scope, `.for_admin` scope, `oauth_authorized?`, `token_expired?`, `requires_reauthorization?`, `oauth_status`, `oauth_status_badge_class`, `generate_postback_url`.

### `spec/requests/api_configurations_spec.rb`
Covers: `POST /api_configurations` — plan limit enforcement (broker connection limit reached) and happy-path creation.

---

## 8. Key Invariants & Non-Obvious Behaviours

1. **`public_uid` is the URL param** — `to_param` returns `public_uid`, not `id`. All controller lookups use `find_by!(public_uid: params[:id])`.
2. **Plan auto-assignment on user creation** — `after_create :assign_free_plan` creates a `Subscription` to `Plan.free` automatically.
3. **OAuth users have no `password_digest`** — password validation is skipped when `provider` is present. Cannot use `User.authenticate_by` for these users.
4. **Email verification gate on login** — `SessionsController#create` blocks unverified users even with correct credentials.
5. **`ApiConfiguration` encryption** — `api_key`, `api_secret`, `access_token` use Rails `encrypts`. Factories must set raw values; raw DB column is ciphertext.
6. **Plan limits enforced in controller, not model** — `can_create_api_configuration?` is checked in `ApiConfigurationsController#create`, not in a model validation.
7. **Admin vs non-admin controller split** — `require_admin` / `require_non_admin` macros ensure admins use `admin/` namespace controllers and regular users cannot access admin routes.
8. **`Session` destroy on password reset** — `PasswordsController#update` calls `@user.sessions.destroy_all` to invalidate all existing sessions.
9. **`Plan.max_*` = `-1` means unlimited** — checked via `unlimited_*?` helpers in `Plan` model and `Plannable` concern.
10. **`DisposableEmailBlockable` blocklist is frozen at boot** — loaded once from `config/disposable_email_domains.yml` into a frozen `Set`.
