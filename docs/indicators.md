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
| `atr` | `atr(interval, period=14)` | Average True Range — Wilder-smoothed; loads `2×period` candles for warm-up | `atr('day', 14) < 50` |
| `macd` | `macd(interval, fast=12, slow=26)` | MACD line (fast EMA − slow EMA); loads `2×slow` candles for warm-up | `macd('day', 12, 26) > 0` |
| `stoch_k` | `stoch_k(interval, period=14)` | Stochastic %K — momentum relative to recent high/low range (0–100); returns 50.0 when all candles share the same price (zero range) | `stoch_k('day', 14) < 20` |
| `vwap` | `vwap(interval)` | Volume Weighted Average Price — `sum(tp×vol)/sum(vol)`, tp=(H+L+C)/3, over all loaded session candles | `ltp() > vwap('5minute')` |
| `adx` | `adx(interval, period=14)` | Average Directional Index — trend strength 0–100 via Wilder smoothing; needs `3×period` candles | `adx('day', 14) > 25` |
| `pivot` | `pivot(interval)` | Classic Pivot Point — `(High + Low + Close) / 3` of the previous candle | `ltp() > pivot('day')` |
| `pivot_r1` | `pivot_r1(interval)` | Pivot Resistance 1 — `2×Pivot − Low` of the previous candle | `ltp() > pivot_r1('day')` |
| `pivot_s1` | `pivot_s1(interval)` | Pivot Support 1 — `2×Pivot − High` of the previous candle | `ltp() < pivot_s1('day')` |
| `current_time` | `current_time()` | Current time (`Time.now`) | `current_time() > parse_time(9, 30)` |
| `parse_time` | `parse_time(hour, minute, second=0)` | Constructs a time value for the current day; raises `ArgumentError` for out-of-range values (hour 0–23, minute 0–59, second 0–59) | `current_time() < parse_time(15, 15)` |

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

---

### 5. `stoch_d`
**Stochastic %D.** SMA of Stochastic %K. Used with `stoch_k()` for crossover signals and overbought/oversold confirmation.

- **Signature**: `stoch_d(interval, k_period=14, d_period=3)`
- **Candle load**: `k_period + d_period` candles
- **Example**: `stoch_k('day', 14) > stoch_d('day', 14, 3)` — bullish crossover

---

### 6. `supertrend`
**SuperTrend.** Trend-following overlay based on ATR. Returns the supertrend value; price above = uptrend, below = downtrend. Extremely popular in Indian markets.

- **Signature**: `supertrend(interval, period=10, multiplier=3)`
- **Candle load**: `2×period` candles for ATR warm-up
- **Example**: `close('day', 0) > supertrend('day', 10, 3)` — price in uptrend

---

### 7. `obv`
**On Balance Volume.** Cumulative volume indicator — adds volume on up-closes, subtracts on down-closes. Used to confirm price trends with volume.

- **Signature**: `obv(interval, offset=0)`
- **Candle load**: loads all available candles up to offset for cumulative calculation
- **Example**: `obv('day', 0) > obv('day', 1)` — OBV rising (volume confirming trend)

---

### 8. `cci`
**Commodity Channel Index.** Momentum oscillator measuring deviation from average price. Values above +100 indicate overbought, below −100 oversold.

- **Signature**: `cci(interval, period=20)`
- **Candle load**: period-based (typical price = (H+L+C)/3)
- **Example**: `cci('day', 20) < -100` — oversold condition

---

### 9. `roc`
**Rate of Change.** Percentage change between current close and close N periods ago. Pure momentum indicator.

- **Signature**: `roc(interval, period=12)`
- **Candle load**: `period + 1` candles
- **Example**: `roc('day', 12) > 0` — positive 12-day momentum

---

### 10. `williams_r`
**Williams %R.** Momentum oscillator (0 to −100). Similar to Stochastic %K but inverted. Values above −20 = overbought, below −80 = oversold.

- **Signature**: `williams_r(interval, period=14)`
- **Candle load**: period-based (high, low, close)
- **Example**: `williams_r('day', 14) < -80` — oversold signal

---

### 11. `mfi`
**Money Flow Index.** Volume-weighted RSI. Combines price and volume to measure buying/selling pressure (0–100). Above 80 = overbought, below 20 = oversold.

- **Signature**: `mfi(interval, period=14)`
- **Candle load**: `period + 1` candles (typical price + volume)
- **Example**: `mfi('day', 14) < 20` — oversold with volume confirmation

---

### 12. `psar`
**Parabolic SAR.** Trend-following stop-and-reverse indicator. Returns the SAR value; price above SAR = uptrend, below = downtrend.

- **Signature**: `psar(interval, af_step=0.02, af_max=0.2)`
- **Candle load**: `20` candles minimum for warm-up
- **Example**: `close('day', 0) > psar('day')` — price above SAR (uptrend)

---

### 13. `dema`
**Double Exponential Moving Average.** Faster-reacting moving average: `2×EMA(period) − EMA(EMA(period))`. Reduces lag compared to standard EMA.

- **Signature**: `dema(interval, period)`
- **Candle load**: `3×period` candles for double EMA warm-up
- **Example**: `close('day', 0) > dema('day', 21)` — price above DEMA

---

### 14. `stddev`
**Standard Deviation.** Statistical measure of price volatility over N periods. Used standalone or as a building block (e.g., Bollinger Bands).

- **Signature**: `stddev(interval, period=20)`
- **Candle load**: period-based (close prices)
- **Example**: `stddev('day', 20) < 10` — low volatility regime

---

### 15. `cmf`
**Chaikin Money Flow.** Measures accumulation/distribution pressure over N periods using close location value and volume. Range: −1 to +1.

- **Signature**: `cmf(interval, period=20)`
- **Candle load**: period-based (high, low, close, volume)
- **Example**: `cmf('day', 20) > 0` — net buying pressure

---

### 18. `tr`
**True Range.** Single-period volatility: `max(H−L, |H−prevC|, |L−prevC|)`. Building block for ATR; useful on its own for volatility filters.

- **Signature**: `tr(interval, offset=0)`
- **Candle load**: `offset + 2` candles (current + previous for gap calculation)
- **Example**: `tr('day', 0) > atr('day', 14)` — today's range exceeds average (expansion day)
