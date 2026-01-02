module TechnicalIndicators
  module High
    extend ActiveSupport::Concern

    def high(interval, candle_number = 0)
      key = "#{id}_#{interval}_#{candle_number}"

      @calculated_data[key] ||= historical_candles.where(
        interval: interval
      ).order(timestamp: :desc)
      .offset(candle_number)
      .first

      @calculated_data[key].high
    end
  end
end
