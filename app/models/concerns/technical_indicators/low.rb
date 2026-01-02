module TechnicalIndicators
  module Low
    extend ActiveSupport::Concern

    def low(interval, candle_number = 0)
      key = "#{id}_#{interval}_#{candle_number}"

      @calculated_data[key] ||= historical_candles.where(
        interval: interval
      ).order(timestamp: :desc)
      .offset(candle_number)
      .first

      @calculated_data[key].low
    end
  end
end
