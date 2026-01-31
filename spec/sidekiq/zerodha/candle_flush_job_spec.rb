require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe Zerodha::CandleFlushJob, type: :job do
  describe '#perform' do
    let(:redis_mock) { instance_double(Redis) }
    let(:bucket) { (5.minutes.ago.to_i / 300) * 300 }
    let(:pattern) { "zerodha_candle:5m:*:#{bucket}" }

    before do
      allow(TradeEqt).to receive(:redis).and_return(redis_mock)
      allow(redis_mock).to receive(:scan_each).with(match: pattern).and_return([].each)
    end

    it 'includes Sidekiq::Job' do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    context 'when market is closed' do
      before do
        allow(TradingDay).to receive(:open?).and_return(false)
      end

      it 'does not process candles' do
        expect(redis_mock).not_to receive(:scan_each)
        described_class.new.perform
      end

      it 'logs warning message' do
        job = described_class.new
        allow(job).to receive(:jid).and_return("test-jid")

        expect(job.job_logger).to receive(:warn).with("Market is closed today")

        job.perform
      end
    end

    context 'when market is open' do
      before do
        allow(TradingDay).to receive(:open?).and_return(true)
      end

      context 'when processing single candle' do
        let!(:instrument) { create(:instrument) }
        let!(:broker) { create(:instruments_broker, instrument: instrument, token: '12345') }
        let(:keys) { [ "zerodha_candle:5m:12345:#{bucket}" ] }
        let(:candle_data) { { 'o' => '100.5', 'h' => '101.0', 'l' => '99.5', 'c' => '100.0' } }

        before do
          allow(redis_mock).to receive(:scan_each).with(match: pattern).and_return(keys.each)
          allow(redis_mock).to receive(:hgetall).with(keys.first).and_return(candle_data)
        end

        it 'scans Redis for candle keys' do
          freeze_time do
            described_class.new.perform

            expect(redis_mock).to have_received(:scan_each).with(match: pattern)
          end
        end

        it 'retrieves candle data from Redis' do
          freeze_time do
            described_class.new.perform

            expect(redis_mock).to have_received(:hgetall).with(keys.first)
          end
        end

        it 'inserts candles into the database' do
          freeze_time do
            expect {
              described_class.new.perform
            }.to change(Instruments::HistoricalCandle, :count).by(1)
          end
        end

        it 'creates candles with correct attributes' do
          freeze_time do
            described_class.new.perform

            candle = Instruments::HistoricalCandle.last
            expect(candle.instrument_id).to eq(instrument.id)
            expect(candle.interval).to eq('5minute')
            expect(candle.open.to_s).to eq('100.5')
            expect(candle.high.to_s).to eq('101.0')
            expect(candle.low.to_s).to eq('99.5')
            expect(candle.close.to_s).to eq('100.0')
          end
        end

        it 'sets the correct timestamp from bucket' do
          freeze_time do
            described_class.new.perform

            candle = Instruments::HistoricalCandle.last
            expect(candle.timestamp).to eq(Time.at(bucket))
          end
        end

        context 'when candle already exists' do
          let!(:existing_candle) do
            create(:instruments_historical_candle,
              instrument: instrument,
              interval: '5minute',
              timestamp: Time.at(bucket),
              open: 50.0,
              high: 55.0,
              low: 45.0,
              close: 52.0
            )
          end

          it 'does not create a duplicate record' do
            freeze_time do
              expect {
                described_class.new.perform
              }.not_to change(Instruments::HistoricalCandle, :count)
            end
          end

          it 'updates the existing candle with new data' do
            freeze_time do
              described_class.new.perform

              existing_candle.reload
              expect(existing_candle.open.to_s).to eq('100.5')
              expect(existing_candle.high.to_s).to eq('101.0')
              expect(existing_candle.low.to_s).to eq('99.5')
              expect(existing_candle.close.to_s).to eq('100.0')
            end
          end
        end
      end

      context 'when processing multiple candles' do
        let!(:instrument1) { create(:instrument) }
        let!(:instrument2) { create(:instrument) }
        let!(:broker1) { create(:instruments_broker, instrument: instrument1, token: '11111') }
        let!(:broker2) { create(:instruments_broker, instrument: instrument2, token: '22222') }
        let(:keys) { [ "zerodha_candle:5m:11111:#{bucket}", "zerodha_candle:5m:22222:#{bucket}" ] }
        let(:candle_data1) { { 'o' => '100.0', 'h' => '105.0', 'l' => '98.0', 'c' => '103.0' } }
        let(:candle_data2) { { 'o' => '200.0', 'h' => '210.0', 'l' => '195.0', 'c' => '205.0' } }

        before do
          allow(redis_mock).to receive(:scan_each).with(match: pattern).and_return(keys.each)
          allow(redis_mock).to receive(:hgetall).with(keys[0]).and_return(candle_data1)
          allow(redis_mock).to receive(:hgetall).with(keys[1]).and_return(candle_data2)
        end

        it 'inserts all candles into the database' do
          freeze_time do
            expect {
              described_class.new.perform
            }.to change(Instruments::HistoricalCandle, :count).by(2)
          end
        end
      end

      context 'when broker token is not found' do
        let(:keys) { [ "zerodha_candle:5m:99999:#{bucket}" ] }
        let(:candle_data) { { 'o' => '100.5', 'h' => '101.0', 'l' => '99.5', 'c' => '100.0' } }

        before do
          allow(redis_mock).to receive(:scan_each).with(match: pattern).and_return(keys.each)
          allow(redis_mock).to receive(:hgetall).with(keys.first).and_return(candle_data)
        end

        it 'skips candles for instruments not in broker mapping' do
          freeze_time do
            expect {
              described_class.new.perform
            }.not_to change(Instruments::HistoricalCandle, :count)
          end
        end

        it 'does not raise an error' do
          freeze_time do
            expect {
              described_class.new.perform
            }.not_to raise_error
          end
        end
      end

      context 'when there are no candle keys in Redis' do
        before do
          allow(redis_mock).to receive(:scan_each).with(match: pattern).and_return([].each)
        end

        it 'does not insert any candles' do
          expect {
            described_class.new.perform
          }.not_to change(Instruments::HistoricalCandle, :count)
        end
      end
    end

    it 'can be enqueued' do
      Sidekiq::Testing.fake! do
        described_class.jobs.clear
        Sidekiq.redis { |conn| conn.flushdb }

        expect { described_class.perform_async }.to change(described_class.jobs, :size).by(1)
      end
    end
  end

  describe '#trigger_aggregation_jobs' do
    let(:redis_mock) { instance_double(Redis) }

    before do
      allow(TradingDay).to receive(:open?).and_return(true)
      allow(TradeEqt).to receive(:redis).and_return(redis_mock)
      allow(redis_mock).to receive(:scan_each).and_return([].each)

      # Clear job queues
      Zerodha::CandleFlushJob.clear
      Zerodha::AggregateDayCandleJob.clear
      Zerodha::Aggregate15MinuteCandleJob.clear
      Zerodha::SyncHistoricalCandleJob.clear

      # Clear sidekiq-unique-jobs locks
      Sidekiq.redis { |conn| conn.flushdb }
    end

    it 'always enqueues AggregateDayCandleJob' do
      described_class.new.perform

      expect(Zerodha::AggregateDayCandleJob.jobs.size).to eq(1)
    end

    context 'when current time is at a 15-minute boundary' do
      it 'enqueues Aggregate15MinuteCandleJob at minute 0' do
        travel_to(Time.current.change(min: 0)) do
          described_class.new.perform

          expect(Zerodha::Aggregate15MinuteCandleJob.jobs.size).to eq(1)
        end
      end

      it 'enqueues Aggregate15MinuteCandleJob at minute 15' do
        travel_to(Time.current.change(min: 15)) do
          described_class.new.perform

          expect(Zerodha::Aggregate15MinuteCandleJob.jobs.size).to eq(1)
        end
      end

      it 'enqueues Aggregate15MinuteCandleJob at minute 30' do
        travel_to(Time.current.change(min: 30)) do
          described_class.new.perform

          expect(Zerodha::Aggregate15MinuteCandleJob.jobs.size).to eq(1)
        end
      end

      it 'enqueues Aggregate15MinuteCandleJob at minute 45' do
        travel_to(Time.current.change(min: 45)) do
          described_class.new.perform

          expect(Zerodha::Aggregate15MinuteCandleJob.jobs.size).to eq(1)
        end
      end

      it 'does not schedule SyncHistoricalCandleJob at 15-minute boundaries' do
        travel_to(Time.current.change(min: 15)) do
          described_class.new.perform

          expect(Zerodha::SyncHistoricalCandleJob.jobs.size).to eq(0)
        end
      end
    end

    context 'when current time is not at a 15-minute boundary' do
      it 'does not enqueue Aggregate15MinuteCandleJob at minute 5' do
        travel_to(Time.current.change(min: 5)) do
          described_class.new.perform

          expect(Zerodha::Aggregate15MinuteCandleJob.jobs.size).to eq(0)
        end
      end

      it 'does not enqueue Aggregate15MinuteCandleJob at minute 23' do
        travel_to(Time.current.change(min: 23)) do
          described_class.new.perform

          expect(Zerodha::Aggregate15MinuteCandleJob.jobs.size).to eq(0)
        end
      end

      it 'does not schedule SyncHistoricalCandleJob at non-hour boundaries' do
        travel_to(Time.current.change(min: 23)) do
          described_class.new.perform

          expect(Zerodha::SyncHistoricalCandleJob.jobs.size).to eq(0)
        end
      end
    end

    context 'when current time is at an hourly boundary' do
      it 'schedules SyncHistoricalCandleJob at minute 0' do
        travel_to(Time.current.change(hour: 10, min: 0)) do
          described_class.new.perform

          expect(Zerodha::SyncHistoricalCandleJob.jobs.size).to eq(1)
          job = Zerodha::SyncHistoricalCandleJob.jobs.first
          expect(job['args'].first).to have_key('from_timestamp')
        end
      end

      it 'sets from_timestamp to 9:15 AM for sync job' do
        travel_to(Time.current.change(hour: 14, min: 0)) do
          described_class.new.perform

          job = Zerodha::SyncHistoricalCandleJob.jobs.first
          from_timestamp = Time.parse(job['args'].first['from_timestamp'])
          expect(from_timestamp.hour).to eq(9)
          expect(from_timestamp.min).to eq(15)
        end
      end
    end
  end
end
