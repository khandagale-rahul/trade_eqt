class Zerodha::AggregateDayCandleJob
  include Sidekiq::Job

  queue_as :default
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 4.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  MARKET_OPEN_HOUR = 9
  MARKET_OPEN_MINUTE = 15

  def perform
    today_open = Date.current.in_time_zone

    # Get all instruments with 5-minute candles today
    instrument_ids = Instruments::HistoricalCandle
      .where(interval: "5minute")
      .where("timestamp >= ?", today_open.change(hour: MARKET_OPEN_HOUR, min: MARKET_OPEN_MINUTE))
      .distinct
      .pluck(:instrument_id)

    instrument_ids.each do |instrument_id|
      aggregate_day_candle(instrument_id, today_open)
    end
  end

  # All instances of this job are the same (no arguments)
  def self.lock_args_method
    []
  end

  private

  def aggregate_day_candle(instrument_id, today_open)
    five_min_candles = Instruments::HistoricalCandle
      .where(instrument_id: instrument_id, interval: "5minute")
      .where("timestamp >= ?", today_open)
      .order(:timestamp)

    return if five_min_candles.empty?

    day_candle = Instruments::HistoricalCandle.find_or_initialize_by(
      instrument_id: instrument_id,
      interval: "day",
      timestamp: today_open.beginning_of_day
    )

    day_candle.assign_attributes(
      open: five_min_candles.first.open,
      high: five_min_candles.maximum(:high),
      low: five_min_candles.minimum(:low),
      close: five_min_candles.last.close,
      volume: five_min_candles.sum(:volume)
    )

    day_candle.save!
  end
end
