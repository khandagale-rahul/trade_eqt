require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe Zerodha::Websocket::HealthCheckJob, type: :job do
  describe '#perform' do
    let(:redis_mock) { instance_double(Redis) }
    let(:current_time) { Time.zone.local(2024, 1, 15, 10, 30, 0) }

    before do
      allow(Redis).to receive(:new).and_return(redis_mock)
      allow(redis_mock).to receive(:get).and_return(nil)
      allow(redis_mock).to receive(:set)
    end

    it 'includes Sidekiq::Job' do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    it 'connects to the WebSocket Redis instance' do
      travel_to(current_time) do
        described_class.new.perform
      end

      expect(Redis).to have_received(:new).with(
        url: ENV.fetch('REDIS_WS_URL', 'redis://localhost:6379/1')
      )
    end

    context 'during trading hours' do
      let(:trading_time) { Time.zone.local(2024, 1, 15, 10, 30, 0) }

      before do
        allow(TradingSession).to receive(:active?).and_return(true)
      end

      context 'when heartbeat is recent' do
        it 'does not trigger restart' do
          travel_to(trading_time) do
            allow(redis_mock).to receive(:get).with('zerodha:ws1:heartbeat').and_return((trading_time.to_i - 5).to_s)
            allow(redis_mock).to receive(:get).with('zerodha:ws2:heartbeat').and_return((trading_time.to_i - 5).to_s)

            expect(Zerodha::Websocket::RestartJob).not_to receive(:perform_async)

            described_class.new.perform
          end
        end
      end

      context 'when heartbeat is missed for batch 1' do
        it 'triggers restart for batch 1' do
          travel_to(trading_time) do
            allow(redis_mock).to receive(:get).with('zerodha:ws1:heartbeat').and_return((trading_time.to_i - 15).to_s)
            allow(redis_mock).to receive(:get).with('zerodha:ws2:heartbeat').and_return((trading_time.to_i - 5).to_s)

            expect(Zerodha::Websocket::RestartJob).to receive(:perform_async).with({ 'batch' => 1 })

            described_class.new.perform
          end
        end

        it 'sets the restart description in Redis' do
          travel_to(trading_time) do
            allow(redis_mock).to receive(:get).with('zerodha:ws1:heartbeat').and_return((trading_time.to_i - 15).to_s)
            allow(redis_mock).to receive(:get).with('zerodha:ws2:heartbeat').and_return((trading_time.to_i - 5).to_s)
            allow(Zerodha::Websocket::RestartJob).to receive(:perform_async)

            described_class.new.perform

            expect(redis_mock).to have_received(:set).with(
              'zerodha:ws1:command:description',
              'Restarted from Health-Check'
            )
          end
        end
      end

      context 'when heartbeat is missed for batch 2' do
        it 'triggers restart for batch 2' do
          travel_to(trading_time) do
            allow(redis_mock).to receive(:get).with('zerodha:ws1:heartbeat').and_return((trading_time.to_i - 5).to_s)
            allow(redis_mock).to receive(:get).with('zerodha:ws2:heartbeat').and_return((trading_time.to_i - 15).to_s)

            expect(Zerodha::Websocket::RestartJob).to receive(:perform_async).with({ 'batch' => 2 })

            described_class.new.perform
          end
        end
      end

      context 'when heartbeat is missed for both batches' do
        it 'triggers restart for both batches' do
          travel_to(trading_time) do
            allow(redis_mock).to receive(:get).with('zerodha:ws1:heartbeat').and_return((trading_time.to_i - 15).to_s)
            allow(redis_mock).to receive(:get).with('zerodha:ws2:heartbeat').and_return((trading_time.to_i - 15).to_s)

            expect(Zerodha::Websocket::RestartJob).to receive(:perform_async).with({ 'batch' => 1 })
            expect(Zerodha::Websocket::RestartJob).to receive(:perform_async).with({ 'batch' => 2 })

            described_class.new.perform
          end
        end
      end

      context 'when heartbeat is nil (never set)' do
        it 'triggers restart for batches with nil heartbeat' do
          travel_to(trading_time) do
            allow(redis_mock).to receive(:get).with('zerodha:ws1:heartbeat').and_return(nil)
            allow(redis_mock).to receive(:get).with('zerodha:ws2:heartbeat').and_return(nil)

            expect(Zerodha::Websocket::RestartJob).to receive(:perform_async).with({ 'batch' => 1 })
            expect(Zerodha::Websocket::RestartJob).to receive(:perform_async).with({ 'batch' => 2 })

            described_class.new.perform
          end
        end
      end
    end

    context 'outside trading hours' do
      let(:non_trading_time) { Time.zone.local(2024, 1, 15, 8, 0, 0) }

      before do
        allow(TradingSession).to receive(:active?).and_return(false)
      end

      it 'does not trigger any restarts' do
        travel_to(non_trading_time) do
          expect(Zerodha::Websocket::RestartJob).not_to receive(:perform_async)

          described_class.new.perform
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
