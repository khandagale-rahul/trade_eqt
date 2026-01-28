require "rails_helper"
require "sidekiq/testing"

RSpec.describe Zerodha::Aggregate15MinuteCandleJob, type: :job do
  describe "#perform" do
    let!(:instrument) { create(:instrument) }

    it "includes Sidekiq::Job" do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    context "when there are 3 consecutive 5-minute candles" do
      let(:bucket_end) { Time.current.beginning_of_minute }
      let(:bucket_start) { bucket_end - 15.minutes }

      before do
        create(:instruments_historical_candle, :five_minute,
          instrument: instrument,
          timestamp: bucket_start,
          open: 100.0,
          high: 105.0,
          low: 98.0,
          close: 102.0,
          volume: 1000
        )
        create(:instruments_historical_candle, :five_minute,
          instrument: instrument,
          timestamp: bucket_start + 5.minutes,
          open: 102.0,
          high: 108.0,
          low: 101.0,
          close: 106.0,
          volume: 1500
        )
        create(:instruments_historical_candle, :five_minute,
          instrument: instrument,
          timestamp: bucket_start + 10.minutes,
          open: 106.0,
          high: 110.0,
          low: 104.0,
          close: 109.0,
          volume: 2000
        )
      end

      it "creates a 15-minute candle" do
        freeze_time do
          expect {
            described_class.new.perform
          }.to change { Instruments::HistoricalCandle.where(interval: "15minute").count }.by(1)
        end
      end

      it "aggregates OHLCV correctly" do
        freeze_time do
          described_class.new.perform

          candle = Instruments::HistoricalCandle.find_by(interval: "15minute", instrument: instrument)
          expect(candle.open).to eq(100.0)
          expect(candle.high).to eq(110.0)
          expect(candle.low).to eq(98.0)
          expect(candle.close).to eq(109.0)
          expect(candle.volume).to eq(4500)
        end
      end

      it "sets the correct timestamp" do
        freeze_time do
          described_class.new.perform

          candle = Instruments::HistoricalCandle.find_by(interval: "15minute", instrument: instrument)
          expect(candle.timestamp).to eq(bucket_start)
        end
      end

      context "when 15-minute candle already exists" do
        let!(:existing_candle) do
          create(:instruments_historical_candle,
            instrument: instrument,
            interval: "15minute",
            timestamp: bucket_start,
            open: 50.0,
            high: 55.0,
            low: 45.0,
            close: 52.0,
            volume: 1000
          )
        end

        it "does not create a duplicate record" do
          freeze_time do
            expect {
              described_class.new.perform
            }.not_to change { Instruments::HistoricalCandle.where(interval: "15minute").count }
          end
        end

        it "updates the existing candle with new aggregated data" do
          freeze_time do
            described_class.new.perform

            existing_candle.reload
            expect(existing_candle.open).to eq(100.0)
            expect(existing_candle.high).to eq(110.0)
            expect(existing_candle.low).to eq(98.0)
            expect(existing_candle.close).to eq(109.0)
            expect(existing_candle.volume).to eq(4500)
          end
        end
      end
    end

    context "when there are only 2 consecutive 5-minute candles" do
      let(:bucket_end) { Time.current.beginning_of_minute }
      let(:bucket_start) { bucket_end - 15.minutes }

      before do
        create(:instruments_historical_candle, :five_minute,
          instrument: instrument,
          timestamp: bucket_start,
          open: 100.0
        )
        create(:instruments_historical_candle, :five_minute,
          instrument: instrument,
          timestamp: bucket_start + 5.minutes,
          open: 102.0
        )
      end

      it "does not create a 15-minute candle" do
        freeze_time do
          expect {
            described_class.new.perform
          }.not_to change { Instruments::HistoricalCandle.where(interval: "15minute").count }
        end
      end
    end

    context "when there are no 5-minute candles" do
      it "does not create any candles" do
        expect {
          described_class.new.perform
        }.not_to change(Instruments::HistoricalCandle, :count)
      end
    end

    context "with multiple instruments" do
      let!(:instrument2) { create(:instrument) }
      let(:bucket_end) { Time.current.beginning_of_minute }
      let(:bucket_start) { bucket_end - 15.minutes }

      before do
        # First instrument - complete set
        [ 0, 5, 10 ].each do |offset|
          create(:instruments_historical_candle, :five_minute,
            instrument: instrument,
            timestamp: bucket_start + offset.minutes,
            volume: 1000
          )
        end

        # Second instrument - complete set
        [ 0, 5, 10 ].each do |offset|
          create(:instruments_historical_candle, :five_minute,
            instrument: instrument2,
            timestamp: bucket_start + offset.minutes,
            volume: 2000
          )
        end
      end

      it "creates 15-minute candles for all instruments with complete data" do
        freeze_time do
          expect {
            described_class.new.perform
          }.to change { Instruments::HistoricalCandle.where(interval: "15minute").count }.by(2)
        end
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
