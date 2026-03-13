# Technical Indicators

## Implemented

| Indicator | Signature | Description | Example |
|-----------|-----------|-------------|---------|
| `close` | `close(interval, offset=0)` | Candle close price | `close('day', 1) > 100` |
| `open` | `open(interval, offset=0)` | Candle open price | `open('day', 0) < close('day', 0)` |
| `high` | `high(interval, offset=0)` | Candle high price | `high('5minute', 1) > high('5minute', 2)` |
| `low` | `low(interval, offset=0)` | Candle low price | `low('day', 0) > low('day', 1)` |
| `ltp` | `ltp()` | Live price from Redis; falls back to previous day close if market closed | `ltp() > close('day', 1)` |
| `sma` | `sma(interval, period)` | Simple Moving Average of close prices over the most recent `period` candles | `sma('day', 20) > sma('day', 50)` |
| `ema` | `ema(interval, period)` | Exponential Moving Average; loads `2×period` candles for warm-up | `ema('day', 9) > ema('day', 21)` |
| `volume` | `volume(interval, offset=0)` | Candle volume at given interval and offset | `volume('day', 0) > volume('day', 1)` |
| `rsi` | `rsi(interval, period)` | Relative Strength Index (Wilder's SMMA); loads `2×period` candles for warm-up | `rsi('day', 14) < 30` |
| `vwma` | `vwma(interval, period)` | Volume-Weighted Moving Average — weighted by volume per candle | `close('day', 0) > vwma('day', 20)` |
| `atr` | `atr(interval, period=14)` | Average True Range — measures volatility; needs `period+1` candles | `atr('day', 14) < 50` |
| `macd` | `macd(interval, fast=12, slow=26)` | MACD line (fast EMA − slow EMA); loads `2×slow` candles for warm-up | `macd('day', 12, 26) > 0` |
| `stoch_k` | `stoch_k(interval, period=14)` | Stochastic %K — momentum relative to recent high/low range (0–100) | `stoch_k('day', 14) < 20` |
| `current_time` | `current_time()` | Current time (`Time.now`) | `current_time() > parse_time(9, 30)` |
| `parse_time` | `parse_time(hour, minute, second=0)` | Constructs a time value for the current day | `current_time() < parse_time(15, 15)` |

---

## Planned

### 1. `macd_signal`
**MACD Signal Line.** EMA of the MACD line. Used alongside `macd()` for crossover entry/exit signals.

- **Signature**: `macd_signal(interval, fast=12, slow=26, signal=9)`
- **Candle load**: `2×slow + signal` candles for warm-up
- **Example**: `macd('day') > macd_signal('day')` — bullish crossover

---

### 2. `bb_upper` / `bb_lower`
**Bollinger Bands.** Price envelope based on SMA ± N standard deviations. Popular for mean-reversion and breakout strategies.

- **Signature**: `bb_upper(interval, period=20, multiplier=2)` / `bb_lower(interval, period=20, multiplier=2)`
- **Candle load**: period-based (SMA + standard deviation)
- **Example**: `close('day', 0) > bb_upper('day', 20, 2)` — breakout above upper band

---

### 3. `highest` / `lowest`
**Highest High / Lowest Low** over N candles. Used for breakout/breakdown strategies and Donchian channel logic.

- **Signature**: `highest(interval, period)` / `lowest(interval, period)`
- **Candle load**: period-based (needs high / low)
- **Example**: `close('day', 0) > highest('day', 52)` — 52-week high breakout

---

### 4. `wma`
**Weighted Moving Average.** Linearly weighted — gives more weight to recent candles compared to SMA.

- **Signature**: `wma(interval, period)`
- **Candle load**: period-based (close prices)
- **Example**: `close('day', 0) > wma('day', 20)` — price above WMA
