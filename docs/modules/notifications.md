# Notifications Module

User notification system using STI (Single Table Inheritance) with Telegram as the delivery channel. Dispatches alerts for rule matches and order status changes.

## Models

### Notification (`app/models/notification.rb`) — Base class
- **STI column**: `type` (string, not null)
- **Columns**: message (text), status (string), type, notifiable_id, notifiable_type, recipient_id (optional), recipient_type (optional)
- **Associations**:
  - `belongs_to :recipient` (polymorphic, optional)
  - `belongs_to :notifiable` (polymorphic)
- **Validations**: presence of status, message
- **AASM State Machine**:
  - Column: `status`
  - States: `pending` (initial), `sent`
  - Event: `mark_as_sent` (pending → sent)
- **Callbacks**: `after_commit :dispatch, on: :create` — calls `Notifications::DispatchService.call(notification: self)`
- **Indices**: (notifiable_type, notifiable_id), (recipient_type, recipient_id)

### RuleExecutionNotification (`app/models/rule_execution_notification.rb`)
- **Inherits**: `Notification` (STI)
- **Callback**: `before_save :set_default_message, if: -> { message.blank? }`
  - Default: "A rule execution has occurred. Please check your dashboard for details."
- **Trigger**: Created when entry/exit rule matches instruments (from ScanEntry/ExitRuleJob)

### OrderNotification (`app/models/order_notification.rb`)
- **Inherits**: `Notification` (STI)
- **No custom methods**
- **Trigger**: Created by PlaceService and PostbackHandler on order status changes

## Services

### Notifications::DispatchService (`app/services/notifications/dispatch_service.rb`)
- **Entry**: `.call(notification:)`
- **Gate checks** (all must pass):
  1. Recipient is a `User`
  2. `recipient.telegram_notification_enabled?`
  3. `recipient.telegram_chat_id` is not blank
- If all pass: enqueues `Notifications::Telegram::SendJob.perform_async(notification.id)`
- Returns early silently if any check fails
- **Design**: Extensible for future channels (email, SMS) via additional checks and jobs

### Notifications::Telegram::ApiService (`app/services/notifications/telegram/api_service.rb`)
- **Constant**: `TELEGRAM_API_BASE = "https://api.telegram.org/bot"`
- **Constructor**: optional `bot_token` (defaults to `Rails.application.credentials.dig(:telegram, :bot_token)`)
- **Methods**:
  - `send_message(chat_id:, text:, parse_mode: nil)` — POST to Telegram sendMessage
  - `set_webhook(url:, secret_token: nil)` — register webhook URL
  - `delete_webhook` — remove webhook
  - `get_webhook_info` — current webhook status
- **Return format**: `{ success: true/false, data: hash_or_nil, error: string_or_nil }`
- **Error handling**: Catches `RestClient::ExceptionWithResponse` (parses body for description), generic errors; logs to Rails.logger and Sentry

### Notifications::Telegram::WebhookHandler (`app/services/notifications/telegram/webhook_handler.rb`)
- **Entry**: `.call(update:)` (class method)
- **Handles**: `/start <token>` command from Telegram
- **Flow**:
  1. Check for message presence (return nil if none)
  2. Check if text starts with "/start"
  3. If no token: send help message
  4. If invalid token (no matching User): send invalid token message
  5. If valid token: connect user (set telegram_chat_id, enable notifications, clear token) → send success message
- **Messages**:
  - Help: "To connect your account, use the connection link from your TradeEqt settings page."
  - Invalid: "Invalid or expired link. Please generate a new connection link from TradeEqt."
  - Success: "Connected! You'll now receive notifications from TradeEqt."

## Background Jobs

### Notifications::Telegram::SendJob (`app/sidekiq/notifications/telegram/send_job.rb`)
- **Queue**: default | **Lock**: until_executed, 1min timeout (unique by notification_id)
- **Parameters**: `notification_id`
- **Flow**:
  1. Fetch notification (catches RecordNotFound)
  2. Return early if already `sent?` (idempotent)
  3. Double-check: recipient is User, telegram_notification_enabled?, chat_id present
  4. Call `ApiService.send_message(chat_id, message)`
  5. Success: `notification.mark_as_sent!`
  6. Failure: log error with response[:error]
- **Re-raises** exceptions for Sidekiq retry

## Controller

### Telegram::WebhookController (`app/controllers/telegram/webhook_controller.rb`)
- `allow_unauthenticated_access` — no auth required
- `skip_before_action :verify_authenticity_token` — CSRF disabled
- **receive action** (POST):
  - Validates secret token: `params[:secret] == credentials.dig(:telegram, :webhook_secret)`
  - Returns 401 if invalid
  - Delegates to `WebhookHandler.call(update: webhook_params.to_h)`
  - Always returns 200 OK (Telegram best practice, even on error)
  - Catches all exceptions, logs to Rails.logger and Sentry
- **Permitted params**: update_id, message: { message_id, date, text, from: { ... }, chat: { id, type } }

## Notification Triggers

| Trigger | Type | Created By |
|---------|------|------------|
| Entry rule match | `RuleExecutionNotification` | `ScanEntryRuleJob` |
| Exit rule match | `RuleExecutionNotification` | `ScanExitRuleJob` |
| Order placed | `OrderNotification` | `Orders::PlaceService` |
| Order completed | `OrderNotification` | `Orders::PostbackHandler` |
| Order rejected | `OrderNotification` | `Orders::PostbackHandler` |
| Order cancelled | `OrderNotification` | `Orders::PostbackHandler` |
| Order open | `OrderNotification` | `Orders::PostbackHandler` |

## Delivery Flow

```
Trigger (rule match / order event)
    ↓ creates Notification record
after_commit :dispatch (on: :create)
    ↓
DispatchService.call
    ↓ checks: User? telegram_enabled? chat_id?
Telegram::SendJob.perform_async(notification_id)
    ↓ double-checks all conditions
Telegram::ApiService.send_message(chat_id, text)
    ↓ success?
notification.mark_as_sent! (pending → sent)
```

## Views

- `app/views/notifications/index.html.haml` — lists user's notifications
- `app/views/notifications/show.html.haml` — notification details
- `app/views/notifications/_notification.html.haml` — list item partial
- `app/views/settings/_notification.html.haml` — Telegram integration settings
- `app/views/admin/settings/_notification.html.haml` — admin notification settings

## User Fields (Telegram Integration)

These fields on the User model control Telegram delivery:
- `telegram_chat_id` — set when user connects via `/start <token>`
- `telegram_notification_enabled` — boolean toggle
- `telegram_connect_token` — one-time token for `/start` command, cleared after connection

## Specs

| Area | File |
|------|------|
| Notification model | `spec/models/notification_spec.rb` |
| RuleExecutionNotification | `spec/models/rule_execution_notification_spec.rb` |
| DispatchService | `spec/services/notifications/dispatch_service_spec.rb` |
| ApiService | `spec/services/notifications/telegram/api_service_spec.rb` |
| WebhookHandler | `spec/services/notifications/telegram/webhook_handler_spec.rb` |
| SendJob | `spec/sidekiq/notifications/telegram/send_job_spec.rb` |

## Key Patterns

- **STI**: Base `Notification` class with `RuleExecutionNotification` and `OrderNotification` subtypes sharing same table
- **after_commit dispatch**: Notification delivery triggered automatically on record creation (not update)
- **Double-check guards**: Both DispatchService and SendJob verify Telegram is enabled — defensive against config changes between enqueue and execution
- **Idempotent delivery**: SendJob checks `notification.sent?` before sending, preventing duplicate messages
- **Fire-and-forget webhook**: Controller always returns 200 OK to Telegram regardless of internal errors
- **Secret token validation**: Webhook endpoint validates `params[:secret]` against stored credentials
- **One-time connect token**: `/start <token>` flow links Telegram chat to user account, then clears the token

## Related Modules
- [Strategies](strategies.md) — ScanEntry/ExitRuleJob creates RuleExecutionNotification
- [Orders](orders.md) — PlaceService and PostbackHandler create OrderNotification
