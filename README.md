# TradeEqt

TradeEqt is an algorithmic trading platform for Indian equities, built with Ruby on Rails. You write trading rules in a small, safe rule language, backtest them on historical data, run them in simulation against live prices, and then trade them automatically through a [Zerodha](https://kite.trade) brokerage account.

```ruby
# Entry: after 9:30, price up 1% on yesterday's close, and yesterday made a higher high
current_time() > parse_time(9, 30) && ltp() > close('day', 1) * 1.01 && high('day', 1) > high('day', 2)

# Exit: take profit at 3%, or cut the loss at 2%
ltp() > entry_price() * 1.03 || ltp() < entry_price() * 0.98
```

**Stack:** Ruby 4.0 · Rails 8.1 · PostgreSQL · Redis (Streams, Lua) · Sidekiq · WebSockets · MongoDB · Hotwire · HAML · RSpec

## Features

- **Screeners:** filter the market with a rule and see which stocks match.
- **Strategies:** combine entry and exit rules with order type, position sizing, stop-loss and daily entry limits. Strategies can be long or short, and move between `draft`, `simulation`, `live` and `inactive`.
- **Automated orders:** market, limit, SL and SL-M intraday orders, with automatic stop-loss, trailing stop-loss and partial-fill handling.
- **Simulation:** runs the same strategy flow on live prices, but fills orders locally instead of sending them to the broker.
- **Backtesting:** replays historical candles bar by bar and reports every trade with summary statistics.
- **Dashboard and charts:** P&L, order status, and candlestick charts with indicator overlays.
- **Rule-writing help:** a Monaco editor with validation, plus a generator that turns a plain-English idea into a prompt you can paste into any AI assistant.
- **Telegram alerts** for orders and rule matches.
- **Accounts and plans:** email or Google sign-in, with usage limits for each plan. Payments are not integrated.
- **Admin area:** users, plans, trading calendar, API logs, exceptions, job logs, missing-candle reports and page analytics.

## How it works

```mermaid
flowchart LR
    Z[Zerodha WebSocket] -->|binary ticks| WS[zerodha_ws x2]
    WS -->|XADD| S[(Redis Stream)]
    S -->|consumer group| C[tick_stream_consumer]
    C -->|live price + candles| R[(Redis)]
    R -->|flush completed 5m candles| J[Sidekiq]
    J --> P[(PostgreSQL)]
    J -->|scan strategies| E[Rule engine]
    R --> E
    E -->|matching stocks| O[Order jobs]
    O -->|live| B[Zerodha REST API]
    O -->|simulation| F[Local fills]
    B -->|postbacks + polling| O
```

1. Two WebSocket processes split the instrument list and write incoming ticks to a Redis Stream.
2. A consumer turns ticks into live prices and 5-minute, 15-minute and daily candles in Redis.
3. Sidekiq saves completed candles to PostgreSQL and then triggers strategy scans.
4. The rule engine evaluates each active strategy, and matches become orders.
5. Broker postbacks and a one-minute sync keep order status up to date.

## Engineering highlights

### A rule language that never uses `eval`

User-written rules are parsed into a syntax tree with Ruby's `Ripper`, validated, compiled into an execution plan, and run by an interpreter that accepts only known operators and indicators. The compiler also works out how much candle history each rule needs, so data is loaded in batches rather than per stock.

The language supports variables, `if/elsif/else` and 21 built-in functions, including RSI, MACD, EMA, ATR and ADX. A new indicator is a single class that is discovered automatically.

Code: [`app/domain/trading_engine`](app/domain/trading_engine) · Docs: [Rule engine](docs/modules/rule_engine.md)

### A real-time pipeline that recovers from crashes

Ticks are acknowledged only after processing, so a restarted consumer picks up anything left unfinished. Recovered ticks update the candles being built, but do not overwrite newer live prices. Candle updates run as Lua scripts, which keeps open/high/low/close values atomic.

Code: [`app/domain/market_data`](app/domain/market_data) · Docs: [Real-time pipeline](docs/modules/realtime_data_pipeline.md)

### Guarding against duplicate orders

With real money involved, retries must not buy twice:

- Order creation uses row locks, backed by a partial unique index in PostgreSQL.
- Each order is sent with a tag. If a broker request fails, the app looks for that tag at the broker before retrying, in case the order did go through.
- Broker postbacks are verified with a checksum, then processed in the background.

Code: [`app/services/orders`](app/services/orders), [`app/sidekiq/orders`](app/sidekiq/orders) · Docs: [Orders](docs/modules/orders.md)

### Security and operations

- Broker keys and access tokens are encrypted in the database.
- Requests are rate-limited with Rack::Attack.
- Sidekiq queues are separated by workload, so slow data syncs do not hold up orders.
- API calls are logged to MongoDB, and errors are reported to Sentry.

## Running it locally

**You need:** Ruby 4.0.1, PostgreSQL, Redis, MongoDB and SQLite.

1. Clone the repository and install the gems:

   ```bash
   git clone https://github.com/khandagale-rahul/trade_eqt.git
   cd trade_eqt
   bundle install
   ```

2. Create `config/database.yml`. This version assumes your system user can connect to PostgreSQL locally:

   ```yaml
   development:
     primary:
       adapter: postgresql
       database: trade_eqt_development
     cache:
       adapter: sqlite3
       database: storage/development_cache.sqlite3
       migrations_paths: db/cache_migrate

   test:
     adapter: postgresql
     database: trade_eqt_test
   ```

3. Generate encryption keys, then add them to your credentials:

   ```bash
   bin/rails db:encryption:init
   bin/rails credentials:edit
   ```

   ```yaml
   # Paste the active_record_encryption block printed by the first command, then add:
   host_url: http://localhost:3000

   # Optional
   google: { client_id: "", client_secret: "" }
   telegram: { bot_token: "", bot_username: "", webhook_secret: "" }
   ```

4. Set up the database and start everything:

   ```bash
   bin/rails db:prepare

   # The seeded admin account starts unverified, so verify it before signing in
   bin/rails runner 'User.find_by!(email_address: "admin@example.com").update!(email_verified: true)'

   RAILS_ENV=development bin/dev
   ```

Open <http://localhost:3000>. Sign in with the admin account defined in [`db/seeds.rb`](db/seeds.rb). Its password is public, so never use it outside your own machine.

Redis defaults to `localhost:6379`, using databases 0 to 3. Override these with `REDIS_URL`, `SIDEKIQ_REDIS_URL`, `REDIS_STREAM_URL` and `REDIS_WS_URL`.

**Market data:** instrument imports, historical candles and live prices need a Zerodha Kite Connect API key, added through the app by an admin user. Without one you can explore the interface and code, but there is no market data to scan or backtest.

## Tests and code quality

The suite has about 2,000 RSpec examples covering models, services, jobs and the rule engine.

```bash
bundle exec rspec      # tests
bin/rubocop            # style
bin/brakeman           # security scan
```

## Project layout

| Path | Contents |
|---|---|
| `app/domain/trading_engine` | Rule parser, validator, compiler, executor and indicators |
| `app/domain/market_data` | WebSocket connection, tick parsing, stream producer and consumer |
| `app/services` | Orders, backtests, imports, notifications and broker API client |
| `app/sidekiq` | Background and scheduled jobs |
| `bin/zerodha_ws`, `bin/tick_stream_consumer` | Long-running market data processes |
| `docs/modules` | Detailed documentation for each module |

More documentation: [Strategies](docs/modules/strategies.md) · [Screeners](docs/modules/screeners.md) · [Backtests](docs/modules/backtests.md) · [Candle aggregation](docs/modules/candle_aggregation.md) · [Indicators](docs/indicators.md) · [Deployment](docs/deployment/SINGLE_INSTANCE.md)

## Current limits

- Zerodha is the only supported broker.
- Only NSE equities and intraday orders are supported.
- Volume-based functions (`volume`, `vwap`, `vwma`) are not usable in rules yet, because the candle loaders do not supply volume.
- Daily indicators with long periods, such as `ema('day', 21)`, may not match when candles are loaded from PostgreSQL, because too little history is fetched.

## Disclaimer

This is a portfolio project, not financial advice. Live mode places real orders with real money, so use it at your own risk.

## Author

Built by [Rahul Khandagale](https://github.com/khandagale-rahul).
