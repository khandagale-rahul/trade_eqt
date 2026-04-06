# frozen_string_literal: true

require "rails_helper"

RSpec.describe Reports::CandleGapsService do
  let(:date) { Date.new(2026, 2, 9) } # Monday

  before do
    # Ensure date is a trading day (weekday, no exception)
    TradingDay.where(date: date).delete_all
  end

  describe ".call" do
    context "when the date is not a trading day" do
      let(:date) { Date.new(2026, 2, 7) } # Saturday

      it "returns an empty report with trading_day: false" do
        report = described_class.call(date: date)

        expect(report.trading_day).to be false
        expect(report.expected_count).to eq(0)
        expect(report.total_instruments).to eq(0)
        expect(report.instruments_with_gaps).to be_empty
      end
    end

    context "when a weekday is marked as a holiday" do
      before { create(:trading_day, date: date, active: false, category: :holiday) }

      it "returns an empty report with trading_day: false" do
        report = described_class.call(date: date)

        expect(report.trading_day).to be false
      end
    end

    context "when instruments have no candle data" do
      it "reports all instruments as gapped" do
        # available_for_trading returns all instruments with a zerodha_token regardless of MIS eligibility
        create(:instrument, :with_zerodha, mis_eligible: false)

        report = described_class.call(date: date)

        expect(report.trading_day).to be true
        expect(report.total_instruments).to eq(1)
        expect(report.complete_count).to eq(0)
        expect(report.gap_count).to eq(1)
      end
    end

    context "with complete candle data" do
      let!(:instrument) { create(:instrument, :tradeable) }

      before do
        expected_timestamps(date).each do |ts|
          create(:instruments_historical_candle, :five_minute,
            instrument: instrument, timestamp: ts)
        end
      end

      it "reports zero gaps" do
        report = described_class.call(date: date)

        expect(report.trading_day).to be true
        expect(report.expected_count).to eq(75)
        expect(report.total_instruments).to eq(1)
        expect(report.complete_count).to eq(1)
        expect(report.gap_count).to eq(0)
        expect(report.instruments_with_gaps).to be_empty
      end
    end

    context "with missing candle data" do
      let!(:instrument) { create(:instrument, :tradeable) }
      let(:all_timestamps) { expected_timestamps(date) }

      before do
        # Create candles for all except the first 3 timestamps (9:15, 9:20, 9:25)
        all_timestamps[3..].each do |ts|
          create(:instruments_historical_candle, :five_minute,
            instrument: instrument, timestamp: ts)
        end
      end

      it "detects instruments with gaps" do
        report = described_class.call(date: date)

        expect(report.gap_count).to eq(1)
        expect(report.complete_count).to eq(0)
        expect(report.instruments_with_gaps.size).to eq(1)

        gap = report.instruments_with_gaps.first
        expect(gap.instrument_id).to eq(instrument.id)
        expect(gap.instrument_symbol).to eq(instrument.symbol)
        expect(gap.expected_count).to eq(75)
        expect(gap.actual_count).to eq(72)
        expect(gap.missing_count).to eq(3)
      end

      it "compresses contiguous missing timestamps into ranges" do
        report = described_class.call(date: date)
        gap = report.instruments_with_gaps.first

        expect(gap.gap_ranges).to eq([ "09:15 - 09:25" ])
      end
    end

    context "with non-contiguous gaps" do
      let!(:instrument) { create(:instrument, :tradeable) }
      let(:all_timestamps) { expected_timestamps(date) }

      before do
        # Remove timestamps at index 0 (9:15) and indices 6,7 (9:45, 9:50)
        skip_indices = [ 0, 6, 7 ]
        all_timestamps.each_with_index do |ts, i|
          next if skip_indices.include?(i)

          create(:instruments_historical_candle, :five_minute,
            instrument: instrument, timestamp: ts)
        end
      end

      it "produces separate ranges for non-contiguous gaps" do
        report = described_class.call(date: date)
        gap = report.instruments_with_gaps.first

        expect(gap.missing_count).to eq(3)
        expect(gap.gap_ranges).to eq([ "09:15", "09:45 - 09:50" ])
      end
    end

    context "with multiple instruments" do
      let!(:complete_instrument) { create(:instrument, :tradeable) }
      let!(:gapped_instrument) { create(:instrument, :tradeable) }
      let!(:non_tradeable_instrument) { create(:instrument, :with_zerodha, mis_eligible: false) }

      before do
        expected_timestamps(date).each do |ts|
          create(:instruments_historical_candle, :five_minute,
            instrument: complete_instrument, timestamp: ts)
        end

        # Only create half the candles for gapped instrument
        expected_timestamps(date).first(37).each do |ts|
          create(:instruments_historical_candle, :five_minute,
            instrument: gapped_instrument, timestamp: ts)
        end
      end

      it "correctly identifies complete and gapped instruments" do
        # available_for_trading returns all instruments including non_tradeable_instrument
        report = described_class.call(date: date)

        expect(report.total_instruments).to eq(3)
        expect(report.complete_count).to eq(1)
        expect(report.gap_count).to eq(2)
        expect(report.instruments_with_gaps.map(&:instrument_id)).to include(gapped_instrument.id, non_tradeable_instrument.id)
      end
    end

    context "with instruments sorted by most missing first" do
      let!(:instrument_few_gaps) { create(:instrument, :tradeable, symbol: "AAA") }
      let!(:instrument_many_gaps) { create(:instrument, :tradeable, symbol: "BBB") }

      before do
        timestamps = expected_timestamps(date)

        # AAA: missing 2 candles
        timestamps[2..].each do |ts|
          create(:instruments_historical_candle, :five_minute,
            instrument: instrument_few_gaps, timestamp: ts)
        end

        # BBB: missing 10 candles
        timestamps[10..].each do |ts|
          create(:instruments_historical_candle, :five_minute,
            instrument: instrument_many_gaps, timestamp: ts)
        end
      end

      it "sorts instruments by most missing first" do
        report = described_class.call(date: date)

        expect(report.instruments_with_gaps.map(&:instrument_symbol)).to eq(%w[BBB AAA])
      end
    end

    context "when date is today with market open" do
      let(:date) { Date.current }

      around do |example|
        # Simulate market being open at 10:00 AM
        travel_to Time.zone.local(date.year, date.month, date.day, 10, 0) do
          example.run
        end
      end

      before do
        TradingDay.where(date: date).delete_all
        # Ensure it's a trading day
        if date.wday == 0 || date.wday == 6
          create(:trading_day, date: date, active: true, category: :special_session)
        end
      end

      it "adjusts expected count based on current time" do
        report = described_class.call(date: date)

        # At 10:00, last completed bucket is 9:55 (floor of (10:00 - 9:15)/5 = 9 buckets, 9:15 to 9:55)
        # That's 9:15, 9:20, 9:25, 9:30, 9:35, 9:40, 9:45, 9:50, 9:55 = 9 timestamps
        expect(report.expected_count).to eq(9)
        expect(report.trading_day).to be true
      end
    end

    context "when date is today before market open" do
      let(:date) { Date.current }

      around do |example|
        travel_to Time.zone.local(date.year, date.month, date.day, 9, 0) do
          example.run
        end
      end

      before do
        TradingDay.where(date: date).delete_all
        if date.wday == 0 || date.wday == 6
          create(:trading_day, date: date, active: true, category: :special_session)
        end
      end

      it "returns zero expected candles" do
        report = described_class.call(date: date)

        expect(report.expected_count).to eq(0)
      end
    end
  end

  private

  def expected_timestamps(date)
    market_open = Time.zone.local(date.year, date.month, date.day, 9, 15)
    last_candle = Time.zone.local(date.year, date.month, date.day, 15, 25)

    timestamps = []
    t = market_open
    while t <= last_candle
      timestamps << t
      t += 5.minutes
    end
    timestamps
  end
end
