module Instruments
  # Computes indicator time-series for chart rendering.
  # Input: candles array in ASC order, each a Hash with :time (unix int), :close, etc.
  # Output: Hash of indicator key => LWC-compatible [{time:, value:}] arrays.
  class ChartIndicatorSeriesService
    SMA_PERIODS  = { sma9: 9, sma20: 20 }.freeze
    EMA_PERIODS  = { ema9: 9, ema20: 20 }.freeze
    BB_PERIOD    = 20
    BB_MULT      = 2
    RSI_PERIOD   = 14
    MACD_FAST    = 12
    MACD_SLOW    = 26
    MACD_SIGNAL  = 9

    def self.call(candles)
      new(candles).call
    end

    def initialize(candles)
      @candles = candles
      @closes  = candles.map { |c| c[:close] }
    end

    def call
      result = {}
      SMA_PERIODS.each  { |key, period| result[key] = sma(period) }
      EMA_PERIODS.each  { |key, period| result[key] = ema(period) }
      result[:bb]   = bollinger_bands(BB_PERIOD, BB_MULT)
      result[:rsi]  = rsi(RSI_PERIOD)
      result[:macd] = macd(MACD_FAST, MACD_SLOW, MACD_SIGNAL)
      result
    end

    private

    def sma(period)
      (period - 1...@candles.size).map do |i|
        avg = @closes[(i - period + 1)..i].sum / period.to_f
        { time: @candles[i][:time], value: avg.round(4) }
      end
    end

    def ema(period)
      return [] if @candles.size < period

      k       = 2.0 / (period + 1)
      ema_val = @closes[0, period].sum / period.to_f
      result  = [ { time: @candles[period - 1][:time], value: ema_val.round(4) } ]

      (period...@candles.size).each do |i|
        ema_val = @closes[i] * k + ema_val * (1 - k)
        result << { time: @candles[i][:time], value: ema_val.round(4) }
      end
      result
    end

    def bollinger_bands(period, mult)
      upper, middle, lower = [], [], []
      (period - 1...@candles.size).each do |i|
        slice   = @closes[(i - period + 1)..i]
        avg     = slice.sum / period.to_f
        std     = Math.sqrt(slice.sum { |c| (c - avg)**2 } / period.to_f)
        t       = @candles[i][:time]
        upper  << { time: t, value: (avg + mult * std).round(4) }
        middle << { time: t, value: avg.round(4) }
        lower  << { time: t, value: (avg - mult * std).round(4) }
      end
      { upper: upper, middle: middle, lower: lower }
    end

    def rsi(period)
      return [] if @candles.size < period + 1

      deltas   = @closes.each_cons(2).map { |a, b| b - a }
      seed     = deltas[0, period]
      avg_gain = seed.sum { |d| d > 0 ? d : 0.0 } / period
      avg_loss = seed.sum { |d| d < 0 ? d.abs : 0.0 } / period
      result   = [ rsi_point(@candles[period][:time], avg_gain, avg_loss) ]

      deltas[period..].each_with_index do |delta, idx|
        gain     = delta > 0 ? delta : 0.0
        loss     = delta < 0 ? delta.abs : 0.0
        avg_gain = (avg_gain * (period - 1) + gain) / period
        avg_loss = (avg_loss * (period - 1) + loss) / period
        result  << rsi_point(@candles[period + 1 + idx][:time], avg_gain, avg_loss)
      end
      result
    end

    def rsi_point(time, avg_gain, avg_loss)
      val = if avg_gain == 0 && avg_loss == 0 then 50.0
            elsif avg_loss == 0 then 100.0
            elsif avg_gain == 0 then 0.0
            else
              rs = avg_gain / avg_loss
              100.0 - (100.0 / (1.0 + rs))
            end
      { time: time, value: val.round(4) }
    end

    def macd(fast, slow, signal)
      fast_series = ema(fast)
      slow_series = ema(slow)

      slow_map = slow_series.to_h { |d| [ d[:time], d[:value] ] }
      fast_map = fast_series.to_h { |d| [ d[:time], d[:value] ] }

      macd_line = slow_map.filter_map do |t, sv|
        next unless fast_map.key?(t)
        { time: t, value: (fast_map[t] - sv).round(4) }
      end.sort_by { |d| d[:time] }

      return { macd_line: [], signal_line: [], histogram: [] } if macd_line.size < signal

      k        = 2.0 / (signal + 1)
      sig_val  = macd_line[0, signal].sum { |d| d[:value] } / signal.to_f
      sig_line = [ { time: macd_line[signal - 1][:time], value: sig_val.round(4) } ]

      macd_line[signal..].each do |d|
        sig_val  = d[:value] * k + sig_val * (1 - k)
        sig_line << { time: d[:time], value: sig_val.round(4) }
      end

      sig_map   = sig_line.to_h { |d| [ d[:time], d[:value] ] }
      histogram = macd_line.filter_map do |d|
        next unless sig_map.key?(d[:time])
        { time: d[:time], value: (d[:value] - sig_map[d[:time]]).round(4) }
      end

      { macd_line: macd_line, signal_line: sig_line, histogram: histogram }
    end
  end
end
