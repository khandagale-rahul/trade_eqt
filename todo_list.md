# TradeEqt — Feature & Bug TODO List

## P0 — Critical for Launch

- [ ] **Payment Gateway Integration** — Razorpay/Stripe/Cashfree for plan purchases, subscription lifecycle (trial/active/expired/renewal), invoicing, payment webhooks
- [ ] **Watchlist** — Watchlist model, multi-watchlist CRUD, real-time LTP display, quick-add from instruments page
- [ ] **Portfolio / Positions View** — Surface `get_positions` and `get_holdings` from Zerodha API into a user-facing positions page with unrealized P&L
- [ ] **Backtesting Engine** — Run entry/exit rules against historical candles, generate simulated trades, produce performance metrics (win rate, max drawdown, Sharpe ratio)
- [ ] **Delivery / CAS Product Type** — Enable `delivery: 2` in Order enum, multi-day position tracking, separate EOD logic from intraday square-off
- [ ] **Email Notifications** — Add email channel to `DispatchService`, configurable per-event email alerts (order fills, strategy triggers, etc.)
- [ ] **Multi-Broker Support** — Angel One, Upstox, Dhan, Fyers adapters using existing `Orders::Adapters::Base` pattern; abstract WebSocket and REST layers

## P1 — Important for Competitiveness

- [ ] **Historical P&L / Trade Reports** — Date-range P&L reports, strategy-wise performance, trade journal, CSV/PDF export for tax filing
- [ ] **Real-Time UI (ActionCable)** — Channels for live order status updates, position P&L ticking, strategy execution progress
- [ ] **Push Notifications (Web/Mobile)** — Web push via service workers, enable commented-out PWA routes
- [ ] **Bracket Orders / OCO** — Target/take-profit leg alongside stop-loss, one-cancels-other logic
- [ ] **Strategy Performance Metrics** — Win rate, risk-reward ratio, max drawdown, Sharpe ratio, avg hold time, expectancy
- [ ] **User Onboarding Flow** — Step-by-step guide (connect broker -> create screener -> create strategy -> deploy simulation), tooltips
- [ ] **Margin Calculator / Capital Allocation** — Surface `user_equity_margins` API to users, margin per strategy, margin requirement preview

## P2 — Nice to Have / Differentiators

- [ ] **Strategy Marketplace / Sharing** — Public marketplace, copy-trading, performance leaderboard
- [ ] **More Technical Indicators** — Bollinger Bands, Supertrend, Ichimoku Cloud, OBV, CCI, Williams %R, Parabolic SAR, Donchian Channel
- [ ] **Visual Rule Builder** — Multi-timeframe rule builder UI (drag-and-drop or visual condition builder)
- [ ] **Price / Indicator Alerts** — User-defined standalone alerts (price crosses X, RSI > 70) independent of strategies
- [ ] **Public REST API** — API keys, rate-limited endpoints for managing strategies, placing orders, reading positions
- [ ] **Options & Futures Support** — Options chain view, Greeks display, multi-leg orders, strategy templates (straddle, iron condor)
- [ ] **Mobile PWA** — Responsive views, enable PWA manifest/service-worker routes, mobile-optimized monitoring
