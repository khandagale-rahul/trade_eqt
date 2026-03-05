require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe MarketData::Timeframe::Flush5mJob, type: :job do
  describe '#perform' do
    let(:redis_mock) { instance_double(Redis) }
    let(:bucket) { (1.minute.ago.to_i / 300) * 300 }
    let(:pattern) { "candle:5m:*:#{bucket}" }

    before do
      allow(TradeEqt).to receive(:redis_stream).and_return(redis_mock)
      allow(redis_mock).to receive(:scan_each).with(match: pattern).and_return([].each)
    end

    it 'includes Sidekiq::Job' do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    context 'when market is closed' do
      before do
        allow(TradingDay).to receive(:active?).and_return(false)
      end

      it 'does not process candles' do
        expect(redis_mock).not_to receive(:scan_each)
        described_class.new.perform
      end

      it 'logs warning message' do
        job = described_class.new
        allow(job).to receive(:jid).and_return("test-jid")

        expect(job.job_logger).to receive(:warn).with("Market session is closed")

        job.perform
      end
    end

    context 'when market is open' do
      let(:pipe_mock) { double("Redis::Pipeline") }

      before do
        allow(TradingDay).to receive(:active?).and_return(true)

        # Mock inline aggregation jobs to prevent side effects
        daily_job = instance_double(MarketData::Timeframe::BuildDailyJob)
        build_15m_job = instance_double(MarketData::Timeframe::Build15mJob)
        allow(MarketData::Timeframe::BuildDailyJob).to receive(:new).and_return(daily_job)
        allow(daily_job).to receive(:perform)
        allow(MarketData::Timeframe::Build15mJob).to receive(:new).and_return(build_15m_job)
        allow(build_15m_job).to receive(:perform)
      end

      context 'when processing single candle' do
        let!(:instrument) { create(:instrument) }
        let(:keys) { [ "candle:5m:#{instrument.id}:#{bucket}" ] }
        let(:candle_data) { { 'o' => '100.5', 'h' => '101.0', 'l' => '99.5', 'c' => '100.0' } }

        before do
          allow(redis_mock).to receive(:scan_each).with(match: pattern).and_return(keys.each)
          allow(redis_mock).to receive(:pipelined).and_yield(pipe_mock).and_return([ candle_data ])
          allow(pipe_mock).to receive(:hgetall)
        end

        it 'scans Redis for candle keys' do
          freeze_time do
            described_class.new.perform

            expect(redis_mock).to have_received(:scan_each).with(match: pattern)
          end
        end

        it 'retrieves candle data via pipeline' do
          freeze_time do
            described_class.new.perform

            expect(pipe_mock).to have_received(:hgetall).with(keys.first)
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
        let(:keys) { [ "candle:5m:#{instrument1.id}:#{bucket}", "candle:5m:#{instrument2.id}:#{bucket}" ] }
        let(:candle_data1) { { 'o' => '100.0', 'h' => '105.0', 'l' => '98.0', 'c' => '103.0' } }
        let(:candle_data2) { { 'o' => '200.0', 'h' => '210.0', 'l' => '195.0', 'c' => '205.0' } }

        before do
          allow(redis_mock).to receive(:scan_each).with(match: pattern).and_return(keys.each)
          allow(redis_mock).to receive(:pipelined).and_yield(pipe_mock).and_return([ candle_data1, candle_data2 ])
          allow(pipe_mock).to receive(:hgetall)
        end

        it 'inserts all candles into the database' do
          freeze_time do
            expect {
              described_class.new.perform
            }.to change(Instruments::HistoricalCandle, :count).by(2)
          end
        end
      end

      context 'when candle data is empty' do
        let!(:instrument) { create(:instrument) }
        let(:keys) { [ "candle:5m:#{instrument.id}:#{bucket}" ] }

        before do
          allow(redis_mock).to receive(:scan_each).with(match: pattern).and_return(keys.each)
          allow(redis_mock).to receive(:pipelined).and_yield(pipe_mock).and_return([ {} ])
          allow(pipe_mock).to receive(:hgetall)
        end

        it 'skips candles with empty data' do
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
    let(:daily_job_instance) { instance_double(MarketData::Timeframe::BuildDailyJob) }
    let(:build_15m_job_instance) { instance_double(MarketData::Timeframe::Build15mJob) }

    before do
      allow(TradingDay).to receive(:active?).and_return(true)
      allow(TradeEqt).to receive(:redis_stream).and_return(redis_mock)
      allow(redis_mock).to receive(:scan_each).and_return([].each)

      # Mock inline aggregation jobs
      allow(MarketData::Timeframe::BuildDailyJob).to receive(:new).and_return(daily_job_instance)
      allow(daily_job_instance).to receive(:perform)
      allow(MarketData::Timeframe::Build15mJob).to receive(:new).and_return(build_15m_job_instance)
      allow(build_15m_job_instance).to receive(:perform)

      # Clear job queues
      MarketData::Timeframe::Flush5mJob.clear
      Strategies::ScheduleExecutionJob.clear
      MarketData::SyncHistoricalCandleJob.clear

      # Clear sidekiq-unique-jobs locks
      Sidekiq.redis { |conn| conn.flushdb }
    end

    it 'runs BuildDailyJob inline' do
      described_class.new.perform

      expect(daily_job_instance).to have_received(:perform)
    end

    it 'runs Build15mJob inline' do
      described_class.new.perform

      expect(build_15m_job_instance).to have_received(:perform)
    end

    context 'when current time is at a 5-minute boundary' do
      it 'enqueues ScheduleExecutionJob at minute 0' do
        travel_to(Time.current.change(min: 0)) do
          described_class.new.perform

          expect(Strategies::ScheduleExecutionJob.jobs.size).to eq(1)
        end
      end

      it 'enqueues ScheduleExecutionJob at minute 5' do
        travel_to(Time.current.change(min: 5)) do
          described_class.new.perform

          expect(Strategies::ScheduleExecutionJob.jobs.size).to eq(1)
        end
      end

      it 'enqueues ScheduleExecutionJob at minute 10' do
        travel_to(Time.current.change(min: 10)) do
          described_class.new.perform

          expect(Strategies::ScheduleExecutionJob.jobs.size).to eq(1)
        end
      end
    end

    context 'when current time is not at a 5-minute boundary' do
      it 'does not enqueue ScheduleExecutionJob at minute 3' do
        travel_to(Time.current.change(min: 3)) do
          described_class.new.perform

          expect(Strategies::ScheduleExecutionJob.jobs.size).to eq(0)
        end
      end

      it 'does not enqueue ScheduleExecutionJob at minute 7' do
        travel_to(Time.current.change(min: 7)) do
          described_class.new.perform

          expect(Strategies::ScheduleExecutionJob.jobs.size).to eq(0)
        end
      end
    end

    context 'when current time is at an hourly boundary' do
      it 'schedules SyncHistoricalCandleJob at minute 0' do
        travel_to(Time.current.change(hour: 10, min: 0)) do
          described_class.new.perform

          expect(MarketData::SyncHistoricalCandleJob.jobs.size).to eq(1)
          job = MarketData::SyncHistoricalCandleJob.jobs.first
          expect(job['args'].first).to have_key('from_timestamp')
        end
      end

      it 'sets from_timestamp to 9:15 AM for sync job' do
        travel_to(Time.current.change(hour: 14, min: 0)) do
          described_class.new.perform

          job = MarketData::SyncHistoricalCandleJob.jobs.first
          from_timestamp = Time.parse(job['args'].first['from_timestamp'])
          expect(from_timestamp.hour).to eq(9)
          expect(from_timestamp.min).to eq(15)
        end
      end
    end

    context 'when current time is not at an hourly boundary' do
      it 'does not schedule SyncHistoricalCandleJob' do
        travel_to(Time.current.change(min: 23)) do
          described_class.new.perform

          expect(MarketData::SyncHistoricalCandleJob.jobs.size).to eq(0)
        end
      end
    end
  end
end
