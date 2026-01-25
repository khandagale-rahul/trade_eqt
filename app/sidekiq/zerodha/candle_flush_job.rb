class Zerodha::CandleFlushJob
  include Sidekiq::Job

  def perform(*args)
    bucket = (5.minutes.ago.to_i / 300) * 300
    pattern = "zerodha_candle:5m:*:#{bucket}"

    keys = TradeEqt.redis.scan_each(match: pattern).to_a
    mapping = Instruments::Broker.zerodha.pluck(:token, :instrument_id).to_h

    candles = keys.map do |key|
      instrument = key.split(":")[2]
      data = TradeEqt.redis.hgetall(key)

      {
        instrument_id: mapping[instrument],
        interval: Instruments::HistoricalCandle.intervals["5minute"],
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
