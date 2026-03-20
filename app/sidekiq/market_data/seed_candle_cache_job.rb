class MarketData::SeedCandleCacheJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :market_data
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  on_conflict: { client: :log, server: :reject }

  INTERVALS = %w[day 5minute 15minute].freeze
  MAX_CANDLES = 100
  INSTRUMENT_BATCH_SIZE = 100

  # Replace any existing member(s) at the same score before inserting, so that
  # running mid-session doesn't create duplicate entries alongside LtpAggregator data.
  LUA_SEED_CANDLE = <<~LUA
    local existing = redis.call('ZRANGEBYSCORE', KEYS[1], ARGV[1], ARGV[1])
    if #existing > 0 then
      redis.call('ZREM', KEYS[1], unpack(existing))
    end
    redis.call('ZADD', KEYS[1], ARGV[1], ARGV[2])
    return 1
  LUA

  def perform
    log_job_start
    start_time = Time.zone.now

    total_candles = 0
    INTERVALS.each do |interval|
      count = seed_interval(interval)
      job_logger.info({ message: "Seeded interval", interval: interval, candles_written: count })
      total_candles += count
    end

    log_job_end(start_time: start_time, total_candles_written: total_candles)
  rescue => e
    log_job_error(e)
    raise
  end

  private

  def seed_interval(interval)
    int_enum = Instruments::HistoricalCandle.intervals[interval]

    sql = <<~SQL
      SELECT instrument_id, timestamp, open, high, low, close
      FROM (
        SELECT
          instrument_id,
          timestamp,
          open,
          high,
          low,
          close,
          ROW_NUMBER() OVER (
            PARTITION BY instrument_id
            ORDER BY timestamp DESC
          ) AS rn
        FROM instruments_historical_candles
        WHERE interval = $1
          AND timestamp >= $3
      ) t
      WHERE rn <= $2
    SQL

    rows = ActiveRecord::Base.connection.exec_query(
      sql,
      "SeedCandleCache",
      [
        ActiveRecord::Relation::QueryAttribute.new(nil, int_enum, ActiveRecord::Type::Integer.new),
        ActiveRecord::Relation::QueryAttribute.new(nil, MAX_CANDLES, ActiveRecord::Type::Integer.new),
        ActiveRecord::Relation::QueryAttribute.new(nil, timestamp_lower_bound(interval), ActiveRecord::Type::DateTime.new)
      ]
    )

    grouped = Hash.new { |h, k| h[k] = [] }
    rows.each { |r| grouped[r["instrument_id"]] << r }

    total = 0
    grouped.each_slice(INSTRUMENT_BATCH_SIZE) do |batch|
      TradeEqt.redis.pipelined do |pipe|
        batch.each do |instrument_id, candles|
          key = "candles:#{interval}:#{instrument_id}"
          candles.each do |candle|
            score  = candle["timestamp"].to_i
            member = JSON.generate({
              "o" => candle["open"].to_f.round(4),
              "h" => candle["high"].to_f.round(4),
              "l" => candle["low"].to_f.round(4),
              "c" => candle["close"].to_f.round(4)
            })
            pipe.eval(LUA_SEED_CANDLE, keys: [ key ], argv: [ score, member ])
          end
          pipe.zremrangebyrank(key, 0, -(MAX_CANDLES + 1))
          total += candles.size
        end
      end
    end

    total
  end

  def timestamp_lower_bound(interval)
    candles_per_day = { "5minute" => 75, "15minute" => 25, "day" => 1 }
    look_back_days = ((MAX_CANDLES + 10.0) / candles_per_day[interval]).ceil
    look_back_days.days.ago.beginning_of_day
  end
end
