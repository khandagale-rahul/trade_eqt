# TradeEqt — Low-Level Architecture

## 1. Data Model (Entity Relationships)

```mermaid
erDiagram
    User {
        string email
        string password_digest
        string telegram_chat_id
        string google_uid
    }
    Subscription {
        int plan_id
        date starts_at
        date ends_at
        string status
    }
    Plan {
        string name
        int price_cents
        jsonb features
    }
    ApiConfiguration {
        string api_key_encrypted
        string access_token_encrypted
        string provider
    }
    Screener {
        string name
        text raw_rules
        bool published
    }
    Strategy {
        string name
        text entry_rules
        text exit_rules
        text pre_execution_rules
        string status
        int entry_order_type
        int exit_order_type
        int product_type
    }
    StrategiesExecution {
        date execution_date
        string status
        time screener_run_at
    }
    Instrument {
        string isin
        string symbol
        int exchange
        int zerodha_token
        int exchange_token
        decimal lot_size
        decimal tick_size
    }
    InstrumentsHistoricalCandle {
        string interval
        datetime timestamp
        decimal open
        decimal high
        decimal low
        decimal close
        int volume
    }
    RuleExecution {
        string rule_type
        text raw_rules
        datetime executed_at
        jsonb matched_instruments
    }
    RuleExecutionsInstrument {
        int instrument_id
        bool matched
        string failure_reason
    }
    Order {
        int order_type
        int product_type
        int transaction_type
        decimal price
        decimal trigger_price
        int quantity
        string status
        string broker_order_id
    }
    OrdersStatusHistory {
        string status
        datetime changed_at
    }
    Trade {
        int quantity
        decimal price
        string transaction_type
        datetime traded_at
    }
    Notification {
        string type
        string status
        text message
    }
    Backtest {
        date from_date
        date to_date
        text entry_rules
        text exit_rules
        decimal total_pnl
        int total_trades
    }
    BacktestsInstrument {
        int instrument_id
    }
    BacktestsTrade {
        decimal entry_price
        decimal exit_price
        int quantity
        decimal pnl
        datetime entry_at
        datetime exit_at
    }
    TradingDay {
        date date
        bool open
    }
    MarketIndex {
        string name
    }

    User ||--o{ Subscription : has
    Subscription }o--|| Plan : belongs_to
    User ||--o{ ApiConfiguration : has
    User ||--o{ Screener : owns
    User ||--o{ Strategy : owns
    User ||--o{ Backtest : runs
    Strategy ||--o{ StrategiesExecution : schedules
    Strategy }o--o{ Screener : linked_to
    StrategiesExecution ||--o{ RuleExecution : triggers
    RuleExecution ||--o{ RuleExecutionsInstrument : evaluates
    RuleExecutionsInstrument }o--|| Instrument : references
    StrategiesExecution ||--o{ Order : produces
    Order }o--|| Instrument : for
    Order ||--o{ OrdersStatusHistory : tracks
    Order ||--o{ Trade : fills
    Order ||--o{ Notification : notifies
    Instrument ||--o{ InstrumentsHistoricalCandle : has
    Backtest ||--o{ BacktestsInstrument : scopes
    Backtest ||--o{ BacktestsTrade : records
    BacktestsTrade }o--|| Instrument : for
```

---

## 2. Real-Time Data Pipeline

```mermaid
sequenceDiagram
    participant Z as Zerodha Exchange
    participant WS as zerodha_ws process
    participant SP as StreamProducer
    participant RS as Redis Stream<br/>(stream:ticks)
    participant SC as tick_stream_consumer
    participant AGG as Tick::Aggregator
    participant LTP as LtpAggregator
    participant R0 as Redis DB-0<br/>(ltp:{id})
    participant DB as PostgreSQL<br/>(instruments_historical_candles)

    Z->>WS: Binary tick frames (WebSocket)
    WS->>SP: Tick::Parser → parsed tick
    SP->>RS: XADD stream:ticks *
    SC->>RS: XREADGROUP candle_group
    RS-->>SC: tick entries
    SC->>AGG: aggregate into 5m candle bucket
    SC->>LTP: update LTP
    LTP->>R0: SET ltp:{instrument_id}
    Note over SC,DB: Every 5 min — Flush5mJob
    SC->>DB: INSERT 5m candle
    Note over DB: Build15mJob / BuildDailyJob (cron)
    DB->>DB: aggregate 5m → 15m → day candles
```

---

## 3. Strategy Execution Flow

```mermaid
sequenceDiagram
    participant Cron as Sidekiq Cron
    participant SEJ as ScheduleExecutionJob
    participant DB as PostgreSQL
    participant SERJ as ScanEntryRuleJob
    participant TE as TradingEngine::Rules::Evaluation
    participant CL as CandleLoader
    participant SEXJ as ScanExitRuleJob
    participant EEJ as EntryExecutionJob
    participant OC as Orders::EntryOrderCreator
    participant PS as Orders::PlaceService
    participant ZA as ZerodhaAdapter
    participant ZAPI as Zerodha REST API
    participant PPJ as ProcessPostbackJob
    participant SLJ as CreateStopLossJob
    participant TSLJ as TrailingStopLossJob

    Cron->>SEJ: daily at market open
    SEJ->>DB: create StrategiesExecution (pending)
    SEJ->>SERJ: enqueue per strategy
    SERJ->>TE: evaluate entry_rules
    TE->>CL: load candles (day / 5m / 15m)
    CL->>DB: query instruments_historical_candles
    TE-->>SERJ: matched instruments
    SERJ->>DB: create RuleExecution + RuleExecutionsInstruments
    SERJ->>EEJ: enqueue per matched instrument

    EEJ->>OC: build Order record
    OC->>DB: INSERT order (pending)
    OC->>PS: place via broker
    PS->>ZA: adapt to Zerodha format
    ZA->>ZAPI: POST /orders
    ZAPI-->>ZA: broker_order_id
    ZA-->>DB: update order (open)

    ZAPI->>PPJ: postback webhook (fill / reject)
    PPJ->>DB: update order status
    PPJ->>SLJ: enqueue (on fill)
    SLJ->>ZA: place SL order
    ZA->>ZAPI: POST /orders (SL)

    Cron->>TSLJ: every 1 min (09–15 IST)
    TSLJ->>DB: load active SL orders
    TSLJ->>DB: get HWM from Redis
    TSLJ->>ZA: modify SL trigger if price moved

    Cron->>SEXJ: at exit time / cron
    SEXJ->>TE: evaluate exit_rules
    TE-->>SEXJ: matched instruments
    SEXJ->>DB: create exit Orders
```

---

## 4. TradingEngine — Rules DSL Pipeline

```mermaid
flowchart LR
    subgraph Input
        RAW["raw_rules\n(text DSL)"]
    end

    subgraph Pipeline["TradingEngine::Rules"]
        P["Parser\n(Ripper/AST)"]
        V["Validator\n(semantics check)"]
        C["Compiler\n(AST → callable)"]
        E["Executor\n(per-instrument eval)"]
    end

    subgraph Indicators["TechnicalIndicators (auto-discovered)"]
        direction TB
        OHLCV["close / open / high / low / volume"]
        LTP2["ltp / entry_price"]
        TIME["current_time / parse_time"]
        MA["sma / ema / macd / rsi"]
        VOL["atr / adx / stoch_k"]
        VWAP2["vwap / vwma"]
        PIVOT["pivot / pivot_r1 / pivot_s1"]
    end

    subgraph DataSources["Data Sources"]
        CL2["CandleLoader\n(DB → cache)"]
        REDIS["RedisCandle\nLoader (5m live)"]
        BTCL["BacktestCandleLoader\n(historical replay)"]
    end

    RAW --> P
    P -->|AST| V
    V -->|validated AST| C
    C -->|lambda| E
    E -->|calls| Indicators
    Indicators --> CL2
    Indicators --> REDIS
    Indicators --> BTCL
    E -->|true/false per instrument| Result["matched_instruments[]"]
```

---

## 5. Order Lifecycle State Machine

```mermaid
stateDiagram-v2
    [*] --> pending : Order created
    pending --> open : Broker accepted
    pending --> rejected : Broker rejected
    open --> partial : Partial fill postback
    open --> complete : Full fill postback
    open --> cancelled : CancelService
    partial --> complete : Remaining fill
    partial --> cancelled : CancelService
    complete --> [*] : SL / TSL job tracks from here
    rejected --> [*]
    cancelled --> [*]

    note right of complete
        CreateStopLossJob fires
        TrailingStopLossJob monitors HWM in Redis
    end note
```

---

## 6. Sidekiq Queue Map

```mermaid
graph LR
    subgraph Queues
        Q1["default\n(1 worker)"]
        Q2["order_processing\n(2 workers)"]
        Q3["strategy_execution\n(2 workers)"]
        Q4["market_data\n(5 workers)"]
        Q5["candle_sync\n(1 worker — rate limited)"]
    end

    Q1 --> J1["WebSocket Start/Stop/Health\nNotifications::Telegram::SendJob\nMaintenance jobs"]
    Q2 --> J2["EntryExecutionJob\nExitExecutionJob\nCreateStopLossJob\nTrailingStopLossJob\nSyncFromBrokerJob\nProcessPostbackJob\nSyncTradesJob"]
    Q3 --> J3["ScheduleExecutionJob\nScanEntryRuleJob\nScanExitRuleJob"]
    Q4 --> J4["Flush5mJob\nBuild15mJob\nBuildDailyJob\nSimulation::CheckSLTriggersJob"]
    Q5 --> J5["SyncHistoricalCandleJob"]
```

---

## 7. Notification Delivery

```mermaid
flowchart TD
    Trigger["Order fill / Rule match / System event"]
    NotifModel["Notification record\n(STI: OrderNotification / RuleExecutionNotification)\nstatus: pending"]
    SendJob["Notifications::Telegram::SendJob"]
    TgService["Notifications::Telegram::ApiService\n(HTTP POST to Telegram Bot API)"]
    TgAPI["Telegram Bot API\n→ user's chat"]
    DB2["Mark notification sent\n(AASM: pending → sent)"]

    Trigger --> NotifModel
    NotifModel --> SendJob
    SendJob --> TgService
    TgService --> TgAPI
    TgAPI --sent--> DB2
```
