# frozen_string_literal: true

module Reports
  class CandleGapsService
    MARKET_OPEN = { hour: 9, min: 15 }.freeze
    MARKET_CLOSE = { hour: 15, min: 30 }.freeze
    CANDLE_INTERVAL_MINUTES = 5
    INTERVAL = "5minute"

    Report = Struct.new(
      :date, :trading_day, :expected_count, :total_instruments,
      :complete_count, :gap_count, :instruments_with_gaps,
      keyword_init: true
    )

    InstrumentGap = Struct.new(
      :instrument_id, :instrument_name, :instrument_symbol,
      :expected_count, :actual_count, :missing_count, :gap_ranges,
      :zerodha_link,
      keyword_init: true
    )

    def self.call(date:)
      new(date).call
    end

    def initialize(date)
      @date = date.to_date
    end

    def call
      unless TradingDay.open?(@date)
        return Report.new(
          date: @date, trading_day: false, expected_count: 0,
          total_instruments: 0, complete_count: 0, gap_count: 0,
          instruments_with_gaps: []
        )
      end

      expected = expected_timestamps
      instruments = Instrument.available_for_trading.order(:symbol)
      total = instruments.count

      return empty_trading_day_report(total) if expected.empty?

      actual_counts = fetch_actual_counts(instruments, expected)
      instruments_with_gaps = build_gap_details(instruments, expected, actual_counts)

      Report.new(
        date: @date,
        trading_day: true,
        expected_count: expected.size,
        total_instruments: total,
        complete_count: total - instruments_with_gaps.size,
        gap_count: instruments_with_gaps.size,
        instruments_with_gaps: instruments_with_gaps.sort_by { |g| -g.missing_count }
      )
    end

    private

    def expected_timestamps
      market_open = Time.zone.local(@date.year, @date.month, @date.day, MARKET_OPEN[:hour], MARKET_OPEN[:min])
      last_candle = Time.zone.local(@date.year, @date.month, @date.day, MARKET_CLOSE[:hour], MARKET_CLOSE[:min]) - CANDLE_INTERVAL_MINUTES.minutes

      if @date == Date.current
        now = Time.zone.now
        if now < market_open
          return []
        elsif now <= last_candle + CANDLE_INTERVAL_MINUTES.minutes
          last_completed = market_open + ((now - market_open) / CANDLE_INTERVAL_MINUTES.minutes).floor * CANDLE_INTERVAL_MINUTES.minutes
          last_candle = [ last_completed - CANDLE_INTERVAL_MINUTES.minutes, market_open ].max
        end
      end

      return [] if last_candle < market_open

      timestamps = []
      t = market_open
      while t <= last_candle
        timestamps << t
        t += CANDLE_INTERVAL_MINUTES.minutes
      end
      timestamps
    end

    def fetch_actual_counts(instruments, expected)
      Instruments::HistoricalCandle
        .where(instrument_id: instruments.select(:id))
        .where(interval: INTERVAL)
        .where(timestamp: expected)
        .group(:instrument_id)
        .count
    end

    def build_gap_details(instruments, expected, actual_counts)
      gap_instrument_ids = instruments.pluck(:id, :name, :symbol).filter_map do |id, name, symbol|
        count = actual_counts[id] || 0
        next if count >= expected.size

        [ id, name, symbol, count ]
      end

      return [] if gap_instrument_ids.empty?

      ids = gap_instrument_ids.map(&:first)

      actual_timestamps_by_instrument = fetch_actual_timestamps(ids, expected)
      broker_by_instrument = fetch_brokers(ids)

      gap_instrument_ids.map do |id, name, symbol, actual_count|
        actual_ts = actual_timestamps_by_instrument[id] || []
        missing_ts = expected - actual_ts
        ranges = compress_to_ranges(missing_ts)

        InstrumentGap.new(
          instrument_id: id,
          instrument_name: name,
          instrument_symbol: symbol,
          expected_count: expected.size,
          actual_count: actual_count,
          missing_count: expected.size - actual_count,
          gap_ranges: ranges,
          zerodha_link: zerodha_chart_url(symbol, broker_by_instrument[id])
        )
      end
    end

    def fetch_brokers(instrument_ids)
      Instruments::Broker
        .where(instrument_id: instrument_ids, broker: :zerodha)
        .order(exchange: :desc)
        .index_by(&:instrument_id)
    end

    def zerodha_chart_url(symbol, broker)
      return nil unless broker

      "https://kite.zerodha.com/markets/ext/chart/web/tvc/#{broker.exchange}/#{symbol}/#{broker.token}"
    end

    def fetch_actual_timestamps(instrument_ids, expected)
      Instruments::HistoricalCandle
        .where(instrument_id: instrument_ids)
        .where(interval: INTERVAL)
        .where(timestamp: expected)
        .pluck(:instrument_id, :timestamp)
        .group_by(&:first)
        .transform_values { |pairs| pairs.map(&:last) }
    end

    def compress_to_ranges(timestamps)
      return [] if timestamps.empty?

      sorted = timestamps.sort
      ranges = []
      range_start = sorted.first
      range_end = sorted.first

      sorted[1..].each do |ts|
        if ts == range_end + CANDLE_INTERVAL_MINUTES.minutes
          range_end = ts
        else
          ranges << format_range(range_start, range_end)
          range_start = ts
          range_end = ts
        end
      end
      ranges << format_range(range_start, range_end)

      ranges
    end

    def format_range(range_start, range_end)
      if range_start == range_end
        range_start.strftime("%H:%M")
      else
        "#{range_start.strftime("%H:%M")} – #{range_end.strftime("%H:%M")}"
      end
    end

    def empty_trading_day_report(total)
      Report.new(
        date: @date, trading_day: true, expected_count: 0,
        total_instruments: total, complete_count: total, gap_count: 0,
        instruments_with_gaps: []
      )
    end
  end
end
