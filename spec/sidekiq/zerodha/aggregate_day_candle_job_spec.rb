require "rails_helper"
require "sidekiq/testing"

RSpec.describe MarketData::Timeframe::BuildDailyJob, type: :job do
  describe "#perform" do
    let!(:instrument) { create(:instrument) }
    let(:today_open) { Date.current.in_time_zone.change(hour: 9, min: 15) }

    it "includes Sidekiq::Job" do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    context "when there are 5-minute candles for today" do
      before do
        create(:instruments_historical_candle, :five_minute,
          instrument: instrument,
          timestamp: today_open,
          open: 100.0,
          high: 105.0,
          low: 98.0,
          close: 102.0,
          volume: 1000
        )
        create(:instruments_historical_candle, :five_minute,
          instrument: instrument,
          timestamp: today_open + 5.minutes,
          open: 102.0,
          high: 108.0,
          low: 101.0,
          close: 106.0,
          volume: 1500
        )
        create(:instruments_historical_candle, :five_minute,
          instrument: instrument,
          timestamp: today_open + 10.minutes,
          open: 106.0,
          high: 110.0,
          low: 104.0,
          close: 109.0,
          volume: 2000
        )
      end

      it "creates a day candle" do
        expect {
          described_class.new.perform
        }.to change { Instruments::HistoricalCandle.where(interval: "day").count }.by(1)
      end

      it "aggregates OHLCV correctly" do
        described_class.new.perform

        candle = Instruments::HistoricalCandle.find_by(interval: "day", instrument: instrument, timestamp: today_open.beginning_of_day)
        expect(candle.open).to eq(100.0)
        expect(candle.high).to eq(110.0)
        expect(candle.low).to eq(98.0)
        expect(candle.close).to eq(109.0)
        expect(candle.volume).to eq(4500)
      end

      it "sets the timestamp to beginning of day" do
        described_class.new.perform

        candle = Instruments::HistoricalCandle.find_by(interval: "day", instrument: instrument)
        expect(candle.timestamp).to eq(today_open.beginning_of_day)
      end
    end

    context "when running multiple times (idempotency)" do
      before do
        create(:instruments_historical_candle, :five_minute,
          instrument: instrument,
          timestamp: today_open,
          open: 100.0,
          high: 105.0,
          low: 98.0,
          close: 102.0,
          volume: 1000
        )
      end

      it "updates the existing day candle instead of creating duplicates" do
        described_class.new.perform

        expect {
          described_class.new.perform
        }.not_to change { Instruments::HistoricalCandle.where(interval: "day").count }
      end

      it "updates values when new 5-minute candles are added" do
        described_class.new.perform

        candle_before = Instruments::HistoricalCandle.find_by(interval: "day", instrument: instrument)
        expect(candle_before.close).to eq(102.0)

        create(:instruments_historical_candle, :five_minute,
          instrument: instrument,
          timestamp: today_open + 5.minutes,
          open: 102.0,
          high: 120.0,
          low: 100.0,
          close: 115.0,
          volume: 2000
        )

        described_class.new.perform

        candle_after = Instruments::HistoricalCandle.find_by(interval: "day", instrument: instrument)
        expect(candle_after.close).to eq(115.0)
        expect(candle_after.high).to eq(120.0)
        expect(candle_after.volume).to eq(3000)
      end
    end

    context "when there are no 5-minute candles for today" do
      before do
        create(:instruments_historical_candle, :five_minute,
          instrument: instrument,
          timestamp: 1.day.ago
        )
      end

      it "does not create any day candles" do
        expect {
          described_class.new.perform
        }.not_to change { Instruments::HistoricalCandle.where(interval: "day").count }
      end
    end

    context "with multiple instruments" do
      let!(:instrument2) { create(:instrument) }

      before do
        [ instrument, instrument2 ].each do |inst|
          create(:instruments_historical_candle, :five_minute,
            instrument: inst,
            timestamp: today_open,
            volume: 1000
          )
        end
      end

      it "creates day candles for all instruments" do
        expect {
          described_class.new.perform
        }.to change { Instruments::HistoricalCandle.where(interval: "day").count }.by(2)
      end
    end

    it "can be enqueued" do
      Sidekiq::Testing.fake! do
        described_class.jobs.clear
        Sidekiq.redis { |conn| conn.flushdb }

        expect { described_class.perform_async }.to change(described_class.jobs, :size).by(1)
      end
    end
  end
end
