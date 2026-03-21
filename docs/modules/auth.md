# Authentication Module

Covers all authentication concerns: email/password sign-in, Google OAuth sign-in and account linking, session management, password reset, and user registration.

---

## Session Management

### `Authentication` concern (`app/controllers/concerns/authentication.rb`)

Included in `ApplicationController`. Enforces authentication on every action by default.

- **`before_action :require_authentication`** — runs on every action; redirects to login if no valid session found
- **`allow_unauthenticated_access(**options)`** — class-level helper to skip the filter for specific actions
- **`authenticated?`** — helper method exposed to views; returns the current session or nil
- **`start_new_session_for(user)`** — creates a `Session` DB record and writes a signed `session_id` cookie (HttpOnly, Secure in production, SameSite: Lax, 24h TTL)
- **`terminate_session`** — destroys the DB session record and deletes the cookie
- **`after_authentication_url`** — returns `session[:return_to_after_authenticating]` (set before redirect to login) or `dashboard_url`
- **`request_authentication`** — saves the current URL to session and redirects to login

### `Session` model (`app/models/session.rb`)

Database-backed session store. Columns: `user_id`, `user_agent`, `ip_address`. Associated via `User#sessions (has_many, dependent: :destroy)`.

### `Current` (`app/models/current.rb`)

`ActiveSupport::CurrentAttributes` with `attribute :session`. `current_user` is accessed via `Current.session.user`.

---

## Email/Password Authentication

### `SessionsController` (`app/controllers/sessions_controller.rb`)

| Action | Route | Notes |
|--------|-------|-------|
| `new` | `GET /session/new` | Renders login form (public layout) |
| `create` | `POST /session` | Rate-limited: 10 req / 3 min |
| `destroy` | `DELETE /session` | Terminates session, redirects to login |

**Sign-in flow (`create`):**
1. `User.authenticate_by(email_address:, password:)` — Rails 7.1 method; constant-time comparison, returns nil on failure
2. Check `user.active?` — redirect with alert if deactivated
3. Check `user.email_verified?` — redirect with alert if unverified
4. `start_new_session_for(user)` → redirect to `after_authentication_url`

### Password validation (`app/models/user.rb`)

Uses `has_secure_password validations: false` to disable built-in presence/length checks, then applies custom validations:

```ruby
validates :password,
  presence: true,
  length: { minimum: 8 },
  format: { with: /\A(?=.*[a-z])(?=.*[A-Z])(?=.*\d)(?=.*[@$!%*?&#])...\z/ },
  if: -> { provider.blank? && (new_record? || password_digest_changed?) }
```

The guard skips validation for OAuth users (provider set) and for non-password updates on existing users. `password_digest_changed?` — not `password_changed?` — is used because `password` is a virtual attribute not tracked by ActiveRecord dirty tracking.

---

## Registration & Email Verification

### `Public::RegistrationsController` (`app/controllers/public/registrations_controller.rb`)

| Action | Route |
|--------|-------|
| `new` | `GET /registrations/new` |
| `create` | `POST /registrations` |
| `verify` | `GET /registrations/verify` |
| `resend_verification` | `POST /registrations/resend_verification` |

Creates user with `email_verified: false`. Sends a verification email; token generated via `generates_token_for(:email_verification, expires_in: 24.hours)`.

---

## Password Reset

### `Public::PasswordsController` (`app/controllers/public/passwords_controller.rb`)

| Action | Route |
|--------|-------|
| `new` | `GET /passwords/new` |
| `create` | `POST /passwords` — rate-limited: 10 req / 3 min |
| `edit` | `GET /passwords/:token/edit` |
| `update` | `PUT /passwords/:token` |

**Reset flow:**
1. Look up user by email — respond with the same generic message whether the email exists or not (prevents enumeration)
2. If user found and not OAuth-only: enqueue `PasswordsMailer.reset(user).deliver_later`
3. OAuth-only users (no `password_digest`) are silently skipped — sending a different message would leak that the email is registered and uses Google sign-in
4. Token validated via `User.find_by_password_reset_token!`; on update, all existing sessions are destroyed

---

## Google OAuth

### Setup (`config/initializers/omniauth.rb`)

```ruby
Rails.application.config.middleware.use OmniAuth::Builder do
  provider :google_oauth2,
    Rails.application.credentials.dig(:google, :client_id),
    Rails.application.credentials.dig(:google, :client_secret),
    scope: "email,profile",
    prompt: "select_account"
end
```

Credentials stored in Rails encrypted credentials under the `:google` key. OmniAuth handles state parameter generation and validation (CSRF protection).

### Routes

```ruby
get  "auth/:provider/callback", to: "oauth_callbacks#create"
post "auth/:provider/callback", to: "oauth_callbacks#create"
get  "auth/failure",            to: "oauth_callbacks#failure"

# Account linking (authenticated users only)
get    "settings/connect_google",    to: "settings#connect_google"
delete "settings/disconnect_google", to: "settings#disconnect_google"
```

### `OauthCallbacksController` (`app/controllers/oauth_callbacks_controller.rb`)

`create` and `failure` are public (`allow_unauthenticated_access`). The callback distinguishes two flows by checking `session[:google_link]`:

**Sign-in flow** (`sign_in_with_google`):
1. `User.find_or_create_from_oauth(auth)` — find or create user (see model section)
2. If deactivated → redirect to login with alert
3. Otherwise:
   - Preserve `return_to_after_authenticating` from session
   - `reset_session` — prevents session fixation
   - Restore saved return URL
   - `start_new_session_for(user)` → redirect to `after_authentication_url`
4. `User::EmailPasswordAccountExists` → redirect to login with message to use email/password
5. `ActiveRecord::RecordInvalid` → log error, redirect to login with generic alert

**Account linking flow** (`link_google_to_current_user`):
1. Verify `auth.info.email == current_user.email_address` — reject if mismatched
2. `current_user.update!(provider:, uid:)`
3. Redirect to settings linked-accounts tab

**Failure action**: routes back appropriately depending on whether it was a sign-in or linking attempt.

### `User` model — OAuth methods (`app/models/user.rb`)

#### `oauth_user?`
```ruby
def oauth_user?
  provider.present?
end
```

#### `find_or_create_from_oauth(auth)` (class method)

Lookup order:
1. Find by `(provider, uid)` → return immediately (returning OAuth user)
2. Find by `email_address`:
   - If found and `oauth_user?` → return (same user, different OAuth session)
   - If found and not `oauth_user?` → raise `EmailPasswordAccountExists`
3. `create!` new user with `email_verified: true` (Google verifies email ownership)
4. Rescues `ActiveRecord::RecordNotUnique` — two concurrent requests raced; re-finds and returns the winner

#### `disconnect_google!`
Guards against disconnecting without a local password (would lock out the user). Raises `RuntimeError` if `password_digest` is blank.

```ruby
def disconnect_google!
  raise "Cannot disconnect Google without a password set" if password_digest.blank?
  update!(provider: nil, uid: nil)
end
```

### Database schema

Migration `20260321093655_add_oauth_fields_to_users`:

```ruby
add_column :users, :provider, :string        # e.g. "google_oauth2", nil for email/password users
add_column :users, :uid, :string             # Google's unique user ID
change_column_null :users, :password_digest, true  # OAuth users have no password
add_index :users, [:provider, :uid], unique: true, where: "provider IS NOT NULL"
```

The partial unique index (`WHERE provider IS NOT NULL`) prevents duplicate OAuth identities while allowing multiple rows with `provider = NULL` (email/password users).

### Settings UI — Account linking (`app/views/settings/_linked_accounts.html.haml`)

- Connected: shows success badge + "Disconnect Google" button (only if `password_digest` is present; otherwise shows "Set a password first" message)
- Not connected: shows "Connect with Google" button linking to `connect_google_settings_path`
- Turbo is disabled on the connect button (`data: { turbo: false }`) because the redirect to `/auth/google_oauth2` is handled by OmniAuth middleware, not a Turbo-compatible Rails response

---

## User States Relevant to Auth

| Column | Type | Notes |
|--------|------|-------|
| `email_address` | string | Normalized to lowercase/stripped on save |
| `password_digest` | string, nullable | Null for OAuth-only users |
| `email_verified` | boolean | Set to `true` automatically for OAuth sign-ups |
| `provider` | string | `"google_oauth2"` for OAuth users, nil for email/password |
| `uid` | string | Provider-specific unique ID |
| `active` | boolean | Inactive users cannot sign in via any method |

---

## Key Files

| File | Purpose |
|------|---------|
| `app/controllers/concerns/authentication.rb` | Session management concern |
| `app/controllers/sessions_controller.rb` | Email/password sign-in |
| `app/controllers/oauth_callbacks_controller.rb` | Google OAuth callback handling |
| `app/controllers/settings_controller.rb` | Account linking/unlinking actions |
| `app/controllers/public/registrations_controller.rb` | User registration |
| `app/controllers/public/passwords_controller.rb` | Password reset |
| `app/models/user.rb` | User model with OAuth and password logic |
| `config/initializers/omniauth.rb` | OmniAuth/Google provider setup |
| `db/migrate/20260321093655_add_oauth_fields_to_users.rb` | OAuth schema additions |
| `spec/requests/oauth_callbacks_spec.rb` | OAuth request specs |
| `spec/requests/passwords_spec.rb` | Password reset request specs |
| `spec/models/user_spec.rb` | User model OAuth specs |
