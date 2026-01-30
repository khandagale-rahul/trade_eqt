class Zerodha::Aggregate15MinuteCandleJob
  include Sidekiq::Job

  queue_as :default
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 5.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  def perform
    # Calculate the 15-minute bucket that just completed
    bucket_end = Time.current.beginning_of_minute
    bucket_start = bucket_end - 15.minutes

    # The 3 5-minute timestamps that make up this 15-minute period
    five_min_timestamps = [
      bucket_start,
      bucket_start + 5.minutes,
      bucket_start + 10.minutes
    ]

    # Find instruments with all 3 5-minute candles
    instrument_ids = Instruments::HistoricalCandle
      .where(interval: "5minute", timestamp: five_min_timestamps)
      .group(:instrument_id)
      .having("COUNT(DISTINCT timestamp) = 3")
      .pluck(:instrument_id)

    return if instrument_ids.empty?

    # Fetch and aggregate
    candles_to_insert = instrument_ids.filter_map do |instrument_id|
      candles = Instruments::HistoricalCandle
        .where(instrument_id: instrument_id, interval: "5minute", timestamp: five_min_timestamps)
        .order(:timestamp)
        .to_a

      next if candles.size != 3

      {
        instrument_id: instrument_id,
        interval: Instruments::HistoricalCandle.intervals["15minute"],
        timestamp: bucket_start,
        open: candles.first.open,
        high: candles.map(&:high).max,
        low: candles.map(&:low).min,
        close: candles.last.close,
        volume: candles.sum(&:volume),
        created_at: Time.current,
        updated_at: Time.current
      }
    end

    Instruments::HistoricalCandle.upsert_all(
      candles_to_insert,
      unique_by: [ :instrument_id, :interval, :timestamp ]
    ) if candles_to_insert.any?
  end

  # All instances of this job are the same (no arguments)
  def self.lock_args_method
    []
  end
end
