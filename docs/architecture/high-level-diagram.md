# TradeEqt — High-Level Architecture

```mermaid
graph TB
    subgraph Client["Client Layer"]
        Browser["Browser (HAML/Stimulus)"]
        TelegramBot["Telegram Bot"]
    end

    subgraph Rails["Rails Application (Port 3000)"]
        Router["Routes / Controllers"]
        Auth["Auth (Email / Google OAuth)"]
        AdminUI["Admin UI\n(users, plans, logs, API configs)"]
        UserUI["User UI\n(screeners, strategies, orders, backtests)"]
        Plannable["Plan Gating (Plannable concern)"]
    end

    subgraph Domain["Domain Layer (app/domain/)"]
        TradingEngine["TradingEngine\n(Rules DSL Pipeline)"]
        MarketDataDomain["MarketData\n(WebSocket + Stream)"]
    end

    subgraph Services["Service Layer (app/services/)"]
        OrderSvc["Orders\n(Place / Cancel / Modify / Sync)"]
        InstrumentSvc["Instruments\n(Import / Historical Candles)"]
        NotifSvc["Notifications\n(Telegram dispatch)"]
        BacktestSvc["Backtest Engine\n(bar-by-bar replay)"]
        ZerodhaApiSvc["Zerodha API Service\n(REST client)"]
    end

    subgraph BackgroundJobs["Background Jobs (Sidekiq)"]
        StrategyJobs["Strategy Jobs\n(Schedule / ScanEntry / ScanExit)"]
        OrderJobs["Order Jobs\n(Entry / Exit / SL / TSL / Postback / Sync)"]
        CandleJobs["Candle Jobs\n(Flush5m / Build15m / BuildDay)"]
        MaintenanceJobs["Maintenance Jobs\n(Trim / Rotate / ImportInstruments)"]
        SimJobs["Simulation Jobs\n(CheckSLTriggers)"]
    end

    subgraph DataStores["Data Stores"]
        Postgres[("PostgreSQL\n(primary DB)")]
        MongoDB[("MongoDB\n(API logs)")]
        Redis0[("Redis DB-0\nApp cache / LTP / TSL HWM")]
        Redis1[("Redis DB-1\nSidekiq queues")]
        Redis2[("Redis DB-2\nTick Stream")]
        Redis3[("Redis DB-3\nWS coordination")]
    end

    subgraph ExternalServices["External Services"]
        ZerodhaWS["Zerodha WebSocket\n(live tick feed)"]
        ZerodhaREST["Zerodha REST API\n(orders / instruments / OAuth)"]
        GoogleOAuth["Google OAuth"]
        TelegramAPI["Telegram Bot API"]
        Sentry["Sentry (error tracking)"]
    end

    subgraph Processes["Long-Running Processes (bin/)"]
        ZerodhaWSProc["zerodha_ws (x2)\nWebSocket supervisors"]
        TickConsumer["tick_stream_consumer\nCandle aggregator"]
    end

    %% User flows
    Browser -->|HTTP| Router
    TelegramBot -->|webhook POST| Router
    Router --> Auth
    Router --> AdminUI
    Router --> UserUI
    Router --> Plannable

    %% Rails → Domain / Services
    UserUI --> TradingEngine
    UserUI --> BacktestSvc
    StrategyJobs --> TradingEngine
    StrategyJobs --> OrderSvc
    OrderSvc --> ZerodhaApiSvc
    InstrumentSvc --> ZerodhaApiSvc
    NotifSvc --> TelegramAPI

    %% Domain → Data
    TradingEngine --> Postgres
    TradingEngine --> Redis0

    %% Real-time pipeline
    ZerodhaWSProc -->|binary ticks| Redis2
    TickConsumer -->|reads stream| Redis2
    TickConsumer -->|aggregated candles| Postgres
    TickConsumer -->|LTP| Redis0
    ZerodhaWSProc -->|heartbeat / control| Redis3
    MarketDataDomain --> ZerodhaWSProc

    %% Jobs → stores
    OrderJobs --> Postgres
    OrderJobs --> Redis0
    CandleJobs --> Postgres
    StrategyJobs --> Postgres

    %% External
    ZerodhaApiSvc --> ZerodhaREST
    ZerodhaWSProc --> ZerodhaWS
    Auth --> GoogleOAuth
    Rails --> Sentry

    %% Sidekiq queue store
    BackgroundJobs --- Redis1
```

## Component Summary

| Layer | Responsibility |
|-------|---------------|
| **Client** | HAML views with Stimulus controllers; Telegram webhooks |
| **Rails Controllers** | HTTP routing, auth, plan gating, admin panel |
| **Domain – TradingEngine** | Rules DSL (Parser → Validator → Compiler → Executor), CandleLoader, indicators |
| **Domain – MarketData** | WebSocket lifecycle, binary tick parsing, stream producer/consumer |
| **Services** | Order placement/sync, instrument imports, notifications, backtest simulation |
| **Sidekiq Jobs** | Strategy scheduling, order lifecycle, candle aggregation, maintenance |
| **Processes** | `zerodha_ws` (WS supervisors), `tick_stream_consumer` (candle builder) |
| **PostgreSQL** | All domain data (instruments, strategies, orders, candles, executions) |
| **MongoDB** | API call logs with TTL (ApiLog model via Mongoid) |
| **Redis DB-0** | LTP prices, trailing SL high-water marks, app cache |
| **Redis DB-1** | Sidekiq job queue and unique-job locks |
| **Redis DB-2** | Redis Stream `stream:ticks` — tick pipeline |
| **Redis DB-3** | WebSocket process coordination (command/heartbeat keys) |
