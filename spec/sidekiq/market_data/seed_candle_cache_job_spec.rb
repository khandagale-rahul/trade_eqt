require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe MarketData::SeedCandleCacheJob, type: :job do
  describe '#perform' do
    it 'includes Sidekiq::Job' do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    it 'uses the market_data queue' do
      expect(described_class.sidekiq_options["queue"]).to eq("market_data")
    end

    context 'with candle data in PostgreSQL' do
      let!(:instrument) { create(:instrument) }
      let(:redis_mock)  { instance_double(Redis) }

      before do
        allow(TradeEqt).to receive(:redis).and_return(redis_mock)
        allow(redis_mock).to receive(:pipelined).and_yield(redis_mock)
        allow(redis_mock).to receive(:eval)
        allow(redis_mock).to receive(:zremrangebyrank)

        create(:instruments_historical_candle,
          instrument: instrument,
          interval: "day",
          timestamp: 1.day.ago.beginning_of_day,
          open: 100.0, high: 110.0, low: 95.0, close: 105.0
        )

        create(:instruments_historical_candle,
          instrument: instrument,
          interval: "5minute",
          timestamp: 1.hour.ago,
          open: 104.0, high: 107.0, low: 103.0, close: 106.0
        )

        create(:instruments_historical_candle,
          instrument: instrument,
          interval: "15minute",
          timestamp: 2.hours.ago,
          open: 102.0, high: 108.0, low: 101.0, close: 106.0
        )
      end

      it 'writes candles to sorted sets for all three intervals' do
        expect(redis_mock).to receive(:eval)
          .with(anything, hash_including(keys: [ "candles:day:#{instrument.id}" ]))
        expect(redis_mock).to receive(:eval)
          .with(anything, hash_including(keys: [ "candles:5minute:#{instrument.id}" ]))
        expect(redis_mock).to receive(:eval)
          .with(anything, hash_including(keys: [ "candles:15minute:#{instrument.id}" ]))

        described_class.new.perform
      end

      it 'stores OHLC values as floats in JSON members' do
        written_members = []
        allow(redis_mock).to receive(:eval) do |_script, opts|
          key = opts[:keys]&.first
          written_members << [ key, opts[:argv][1] ] if key&.include?("day")
        end

        described_class.new.perform

        member = JSON.parse(written_members.first[1])
        expect(member).to include("o", "h", "l", "c")
        expect(member["o"]).to be_a(Numeric)
      end

      it 'uses the candle timestamp as the sorted set score' do
        candle_time = 1.day.ago.beginning_of_day
        scores = []
        allow(redis_mock).to receive(:eval) do |_script, opts|
          key = opts[:keys]&.first
          scores << opts[:argv][0] if key&.include?("day")
        end

        described_class.new.perform

        expect(scores).to include(candle_time.to_i)
      end

      it 'trims sorted sets to MAX_CANDLES entries' do
        expect(redis_mock).to receive(:zremrangebyrank)
          .with("candles:day:#{instrument.id}", 0, -(described_class::MAX_CANDLES + 1))

        described_class.new.perform
      end
    end

    context 'with no candle data' do
      let(:redis_mock) { instance_double(Redis) }

      before do
        allow(TradeEqt).to receive(:redis).and_return(redis_mock)
        allow(redis_mock).to receive(:pipelined).and_yield(redis_mock)
      end

      it 'completes without error' do
        expect { described_class.new.perform }.not_to raise_error
      end

      it 'makes no eval calls' do
        expect(redis_mock).not_to receive(:eval)
        described_class.new.perform
      end
    end

    it 'can be enqueued' do
      Sidekiq::Testing.fake! do
        described_class.jobs.clear
        Sidekiq.redis { |conn| conn.flushdb }

        expect {
          described_class.perform_async
        }.to change { described_class.jobs.size }.by(1)
      end
    end
  end
end
