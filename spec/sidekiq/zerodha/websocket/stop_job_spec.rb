require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe Zerodha::Websocket::StopJob, type: :job do
  describe '#perform' do
    let(:redis_mock) { instance_double(Redis) }

    before do
      allow(Redis).to receive(:new).and_return(redis_mock)
      allow(redis_mock).to receive(:set)
    end

    it 'includes Sidekiq::Job' do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    context 'when market is closed' do
      before do
        allow(TradingDay).to receive(:open?).and_return(false)
      end

      it 'does not send stop commands' do
        expect(redis_mock).not_to receive(:set)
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

      it 'connects to WebSocket Redis' do
        described_class.new.perform

        expect(Redis).to have_received(:new).with(
          url: ENV.fetch('REDIS_WS_URL', 'redis://localhost:6379/1')
        )
      end

      it 'sets stop command for batch 1' do
        described_class.new.perform

        expect(redis_mock).to have_received(:set).with('zerodha:ws1:command', 'stop')
      end

      it 'sets stop command for batch 2' do
        described_class.new.perform

        expect(redis_mock).to have_received(:set).with('zerodha:ws2:command', 'stop')
      end

      it 'sets stop commands for all batches' do
        described_class.new.perform

        expect(redis_mock).to have_received(:set).with('zerodha:ws1:command', 'stop').once
        expect(redis_mock).to have_received(:set).with('zerodha:ws2:command', 'stop').once
      end
    end

    it 'can be enqueued' do
      Sidekiq::Testing.fake! do
        expect { described_class.perform_async }.to change(described_class.jobs, :size).by(1)
      end
    end
  end
end
