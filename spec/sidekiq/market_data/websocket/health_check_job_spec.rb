require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe MarketData::Websocket::HealthCheckJob, type: :job do
  describe '#perform' do
    let(:redis_mock) { instance_double(Redis) }
    let(:current_time) { Time.zone.local(2024, 1, 15, 10, 30, 0) }

    before do
      allow(TradeEqt).to receive(:redis_ws).and_return(redis_mock)
      allow(redis_mock).to receive(:get).and_return(nil)
      allow(redis_mock).to receive(:set)
    end

    it 'includes Sidekiq::Job' do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    context 'when market is closed (not a trading day)' do
      before do
        allow(TradingDay).to receive(:active?).and_return(false)
      end

      it 'does not perform health checks' do
        expect(redis_mock).not_to receive(:get).with('zerodha:ws1:heartbeat')
        expect(redis_mock).not_to receive(:get).with('zerodha:ws2:heartbeat')
        described_class.new.perform
      end

      it 'logs warning message' do
        job = described_class.new
        allow(job).to receive(:jid).and_return("test-jid")

        expect(job.job_logger).to receive(:warn).with("WebSocket processes should not be running (trading session inactive)")

        job.perform
      end
    end

    context 'when market is open (trading day)' do
      before do
        allow(TradingDay).to receive(:active?).and_return(true)
      end

      it 'uses the WebSocket Redis pool' do
        travel_to(current_time) do
          described_class.new.perform
        end

        expect(TradeEqt).to have_received(:redis_ws)
      end

      context 'during trading hours' do
        let(:trading_time) { Time.zone.local(2024, 1, 15, 10, 30, 0) }

        before do
          allow(TradingDay).to receive(:active?).and_return(true)
        end

        context 'when heartbeats are recent' do
          it 'does not trigger restart' do
            travel_to(trading_time) do
              allow(redis_mock).to receive(:get).with('zerodha:ws1:heartbeat').and_return((trading_time.to_i - 5).to_s)
              allow(redis_mock).to receive(:get).with('zerodha:ws2:heartbeat').and_return((trading_time.to_i - 5).to_s)

              expect(MarketData::Websocket::RestartJob).not_to receive(:perform_async)

              described_class.new.perform
            end
          end
        end

        context 'when batch 1 heartbeat is stale' do
          it 'triggers restart for batch 1' do
            travel_to(trading_time) do
              allow(redis_mock).to receive(:get).with('zerodha:ws1:heartbeat').and_return((trading_time.to_i - 15).to_s)
              allow(redis_mock).to receive(:get).with('zerodha:ws2:heartbeat').and_return((trading_time.to_i - 5).to_s)

              expect(MarketData::Websocket::RestartJob).to receive(:perform_async).with({ 'batch' => 1 })

              described_class.new.perform
            end
          end

          it 'sets the restart description in Redis' do
            travel_to(trading_time) do
              allow(redis_mock).to receive(:get).with('zerodha:ws1:heartbeat').and_return((trading_time.to_i - 15).to_s)
              allow(redis_mock).to receive(:get).with('zerodha:ws2:heartbeat').and_return((trading_time.to_i - 5).to_s)
              allow(MarketData::Websocket::RestartJob).to receive(:perform_async)

              described_class.new.perform

              expect(redis_mock).to have_received(:set).with(
                'zerodha:ws1:command:description',
                'Restarted from Health-Check'
              )
            end
          end
        end

        context 'when batch 2 heartbeat is stale' do
          it 'triggers restart for batch 2' do
            travel_to(trading_time) do
              allow(redis_mock).to receive(:get).with('zerodha:ws1:heartbeat').and_return((trading_time.to_i - 5).to_s)
              allow(redis_mock).to receive(:get).with('zerodha:ws2:heartbeat').and_return((trading_time.to_i - 15).to_s)

              expect(MarketData::Websocket::RestartJob).to receive(:perform_async).with({ 'batch' => 2 })

              described_class.new.perform
            end
          end
        end

        context 'when both heartbeats are stale' do
          it 'triggers restart for both batches' do
            travel_to(trading_time) do
              allow(redis_mock).to receive(:get).with('zerodha:ws1:heartbeat').and_return((trading_time.to_i - 15).to_s)
              allow(redis_mock).to receive(:get).with('zerodha:ws2:heartbeat').and_return((trading_time.to_i - 15).to_s)

              expect(MarketData::Websocket::RestartJob).to receive(:perform_async).with({ 'batch' => 1 })
              expect(MarketData::Websocket::RestartJob).to receive(:perform_async).with({ 'batch' => 2 })

              described_class.new.perform
            end
          end
        end

        context 'when heartbeats are missing' do
          it 'triggers restart for batches with nil heartbeat' do
            travel_to(trading_time) do
              allow(redis_mock).to receive(:get).with('zerodha:ws1:heartbeat').and_return(nil)
              allow(redis_mock).to receive(:get).with('zerodha:ws2:heartbeat').and_return(nil)

              expect(MarketData::Websocket::RestartJob).to receive(:perform_async).with({ 'batch' => 1 })
              expect(MarketData::Websocket::RestartJob).to receive(:perform_async).with({ 'batch' => 2 })

              described_class.new.perform
            end
          end
        end
      end

      context 'outside trading hours' do
        let(:non_trading_time) { Time.zone.local(2024, 1, 15, 8, 0, 0) }

        before do
          allow(TradingDay).to receive(:active?).and_return(false)
        end

        it 'does not trigger any restarts' do
          travel_to(non_trading_time) do
            expect(MarketData::Websocket::RestartJob).not_to receive(:perform_async)

            described_class.new.perform
          end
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
end
