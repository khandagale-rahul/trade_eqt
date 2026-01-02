module TechnicalIndicators
  module Low
    extend ActiveSupport::Concern

    def low(interval, candle_number = 0)
      key = "#{interval}_#{candle_number}"

      @calculated_data ||= {}
      @calculated_data[key] ||= historical_candles
        .where(interval: interval)
        .order(timestamp: :desc)
        .limit(1)
        .offset(candle_number)
        .first

      @calculated_data[key]&.low
    end
  end
end
