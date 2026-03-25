module AiAssist
  class PromptGenerator
    RULE_TYPE_CONTEXT = {
      "screener" => {
        title: "screener filter rule",
        description: "A screener filter scans all instruments and selects those that match your criteria. " \
                     "The rule must return true/false for each instrument."
      },
      "entry" => {
        title: "strategy entry rule",
        description: "An entry rule decides when to enter (buy) a trade for an instrument. " \
                     "The rule must return true/false — true means enter the trade."
      },
      "exit" => {
        title: "strategy exit rule",
        description: "An exit rule decides when to exit (sell) an open trade. " \
                     "The rule must return true/false — true means exit the trade. " \
                     "You also have access to entry_price() which gives the average price at which the trade was entered."
      }
    }.freeze

    # Indicators available in all rule types
    BASE_INDICATORS = <<~INDICATORS
      --- PRICE & OHLCV ---

      close(interval, offset=0)
        Closing price of a candle.
        interval: 'day', '5minute', or '15minute'
        offset: 0 = current/latest candle, 1 = previous candle, 2 = two candles ago, etc.
        Example: close('day', 1) > 100   → previous day's close above 100

      open(interval, offset=0)
        Opening price of a candle.
        Example: close('day', 0) > open('day', 0)   → today's candle is green (close above open)

      high(interval, offset=0)
        High price of a candle.
        Example: high('5minute', 1) > high('5minute', 2)   → higher high pattern

      low(interval, offset=0)
        Low price of a candle.
        Example: low('day', 0) > low('day', 1)   → higher low pattern

      volume(interval, offset=0)
        Volume of a candle.
        Example: volume('day', 0) > volume('day', 1) * 1.5   → today's volume 50% above yesterday

      --- REAL-TIME ---

      ltp()
        Last traded price (real-time). During active market hours, this is the live tick price.
        Example: ltp() > close('day', 1)   → LTP above previous close

      current_time()
        Current market time. Use with parse_time() for time-based conditions.
        Example: current_time() > parse_time(9, 30)   → after 9:30 AM

      parse_time(hour, minute)
        Creates a time value for comparison with current_time().
        hour: 0-23, minute: 0-59
        Example: current_time() < parse_time(15, 0)   → before 3:00 PM

      --- MOVING AVERAGES ---

      sma(interval, period)
        Simple Moving Average of closing prices over 'period' candles.
        Example: close('day', 0) > sma('day', 20)   → price above 20-day SMA

      ema(interval, period)
        Exponential Moving Average of closing prices over 'period' candles.
        Example: ema('day', 9) > ema('day', 21)   → 9 EMA crossed above 21 EMA (bullish)

      vwma(interval, period)
        Volume-Weighted Moving Average over 'period' candles.
        Example: close('day', 0) > vwma('day', 20)

      --- MOMENTUM & OSCILLATORS ---

      rsi(interval, period=14)
        Relative Strength Index. Scale 0–100.
        Below 30 = oversold (potential buy signal), above 70 = overbought (potential sell signal).
        Example: rsi('day', 14) < 30   → RSI oversold on daily timeframe

      macd(interval, fast=12, slow=26)
        MACD line = fast EMA minus slow EMA.
        Positive value = bullish momentum, negative = bearish momentum.
        Example: macd('day', 12, 26) > 0   → bullish MACD

      stoch_k(interval, period=14)
        Stochastic %K oscillator. Scale 0–100.
        Below 20 = oversold, above 80 = overbought.
        Example: stoch_k('day', 14) < 20   → stochastic oversold

      --- VOLATILITY ---

      atr(interval, period=14)
        Average True Range — measures price volatility.
        Example: atr('day', 14) > 10   → high volatility day (ATR above 10)

      adx(interval, period=14)
        Average Directional Index — measures trend strength. Scale 0–100.
        Above 25 = strong trend, below 20 = weak/ranging market.
        Example: adx('day', 14) > 25   → strong trend present

      --- VOLUME-WEIGHTED ---

      vwap(interval)
        Volume Weighted Average Price across all candles in the session.
        Example: ltp() > vwap('5minute')   → price above VWAP (bullish intraday bias)

      --- PIVOT POINTS ---

      pivot(interval)
        Classic Pivot Point: (High + Low + Close) / 3 of the previous candle.
        Example: ltp() > pivot('day')   → LTP above pivot point

      pivot_r1(interval)
        Pivot Resistance 1: 2 × Pivot − Low of previous candle.
        Example: ltp() > pivot_r1('day')   → LTP above first resistance

      pivot_s1(interval)
        Pivot Support 1: 2 × Pivot − High of previous candle.
        Example: ltp() > pivot_s1('day')   → LTP above first support
    INDICATORS

    EXIT_ONLY_INDICATORS = <<~INDICATORS

      --- EXIT RULE ONLY ---

      entry_price()
        The average price at which this trade was entered. Only available in exit rules.
        Example: ltp() > entry_price() * 1.03   → price 3% above entry (take profit)
        Example: ltp() < entry_price() * 0.98   → price 2% below entry (stop loss)
    INDICATORS

    DSL_RULES = <<~RULES
      1. The rule MUST end with a boolean comparison (using <, >, <=, >=, ==, !=, &&, ||).
         WRONG: close('day', 1) + 10      ← arithmetic result, not boolean
         RIGHT: close('day', 1) + 10 > 100

      2. You can assign variables at the top to avoid repetition:
         prev = close('day', 1)
         prev > 100 && prev < 200

      3. if/elsif/else is supported. Each branch body must have exactly ONE expression:
         if rsi('day', 14) < 30
           ltp() > close('day', 1)
         elsif rsi('day', 14) > 70
           ltp() < close('day', 1)
         else
           close('day', 0) > sma('day', 20)
         end

      4. Conditions inside if/elsif MUST be comparisons or logical expressions.
         WRONG: if ltp() + 100   ← arithmetic is not a valid condition
         RIGHT: if ltp() > 100

      5. Offsets must be non-negative integers (0, 1, 2, ...).
         Offset 0 = current/latest, 1 = one period back, 2 = two periods back, etc.
    RULES

    BASE_EXAMPLES = <<~EXAMPLES
      Example 1 — simple price above moving average:
        close('day', 0) > sma('day', 200)

      Example 2 — RSI oversold with price confirmation:
        rsi('day', 14) < 30 && ltp() > close('day', 1)

      Example 3 — variable assignment to avoid repetition:
        prev = close('day', 1)
        prev > 100 && prev < 200

      Example 4 — conditional logic:
        if close('day', 0) > 500
          close('day', 0) > sma('day', 50)
        else
          close('day', 0) > sma('day', 20)
        end

      Example 5 — time-based condition:
        current_time() > parse_time(9, 30) && ltp() > vwap('5minute')
    EXAMPLES

    EXIT_EXAMPLES = <<~EXAMPLES

      Example 6 — exit using entry price (take profit or stop loss):
        ltp() > entry_price() * 1.05 || ltp() < entry_price() * 0.97
    EXAMPLES

    def self.call(description:, rule_type:)
      new(description: description, rule_type: rule_type).call
    end

    def initialize(description:, rule_type:)
      @description = description
      @rule_type   = rule_type
    end

    def call
      context    = RULE_TYPE_CONTEXT[@rule_type]
      indicators = BASE_INDICATORS + (@rule_type == "exit" ? EXIT_ONLY_INDICATORS : "")
      examples   = BASE_EXAMPLES + (@rule_type == "exit" ? EXIT_EXAMPLES : "")

      <<~PROMPT
        I need you to translate a trading strategy description into a rule for a trading platform called TradeEqt.

        ================================================================
        == CONTEXT
        ================================================================
        You are generating a #{context[:title]}.
        #{context[:description]}

        ================================================================
        == AVAILABLE INDICATORS (the ONLY functions you may use)
        ================================================================
        #{indicators.strip}

        ================================================================
        == AVAILABLE INTERVALS
        ================================================================
        'day'       — daily candles
        '5minute'   — 5-minute intraday candles
        '15minute'  — 15-minute intraday candles

        ================================================================
        == ALLOWED OPERATORS
        ================================================================
        Comparison : <  >  <=  >=  ==  !=
        Logical    : &&  ||
        Arithmetic : +  -  *  /  %

        ================================================================
        == DSL SYNTAX RULES
        ================================================================
        #{DSL_RULES.strip}

        ================================================================
        == EXAMPLES
        ================================================================
        #{examples.strip}

        ================================================================
        == !! CRITICAL CONSTRAINT — READ CAREFULLY !!
        ================================================================
        You MUST ONLY use indicators from the list above.

        If the strategy requires ANY indicator that is NOT in the above list
        (for example: Bollinger Bands, Williams %R, OBV, Stochastic %D, CCI,
        Ichimoku, Parabolic SAR, DEMA, TEMA, or any other indicator not listed),
        you MUST respond with ONLY this message and nothing else:

          Cannot generate rule. The following indicators are not available in the system: [list the missing indicator names]

        Do NOT generate any partial code.
        Do NOT suggest workarounds using available indicators.
        Do NOT explain what the missing indicator does.

        ================================================================
        == OUTPUT FORMAT (only when all required indicators ARE available)
        ================================================================
        1. Write ONE sentence in plain English explaining what the rule does.
        2. Then output the rule code, clearly labeled like this:

        RULE:
        [your rule code here — plain text only, no markdown, no backticks, no code fences]

        ================================================================
        == USER REQUEST
        ================================================================
        #{@description}
      PROMPT
    end
  end
end
