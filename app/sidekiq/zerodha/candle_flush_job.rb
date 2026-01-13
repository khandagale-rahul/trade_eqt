class Zerodha::CandleFlushJob
  include Sidekiq::Job

  def perform(*args)
    bucket = 1.minute.ago.beginning_of_minute.to_i
    pattern = "zerodha_candle:1m:*:#{bucket}"

    keys = TradeEqt.redis.scan_each(match: pattern).to_a
    mapping = Instruments::Broker.zerodha.pluck(:token, :instrument_id).to_h

    candles = keys.map do |key|
      instrument = key.split(":")[2]
      data = TradeEqt.redis.hgetall(key)

      {
        instrument_id: mapping[instrument],
        interval: Instruments::HistoricalCandle.intervals["minute"],
        timestamp: Time.at(bucket),
        open: data["o"],
        high: data["h"],
        low: data["l"],
        close: data["c"],
        created_at: Time.current,
        updated_at: Time.current
      }
    end

    Instruments::HistoricalCandle.insert_all(candles) if candles.any?
  end
end
