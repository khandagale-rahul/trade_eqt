require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe Zerodha::Websocket::RestartJob, type: :job do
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

      it 'does not send restart command' do
        expect(redis_mock).not_to receive(:set)
        described_class.new.perform({ 'batch' => 1 })
      end

      it 'logs warning message' do
        job = described_class.new
        allow(job).to receive(:jid).and_return("test-jid")

        expect(job.job_logger).to receive(:warn).with("Market is closed today")

        job.perform({ 'batch' => 1 })
      end
    end

    context 'when market is open' do
      before do
        allow(TradingDay).to receive(:open?).and_return(true)
      end

      it 'connects to WebSocket Redis' do
        described_class.new.perform({ 'batch' => 1 })

        expect(Redis).to have_received(:new).with(
          url: ENV.fetch('REDIS_WS_URL', 'redis://localhost:6379/1')
        )
      end

      it 'sets restart command for the specified batch' do
        described_class.new.perform({ 'batch' => 1 })

        expect(redis_mock).to have_received(:set).with('zerodha:ws1:command', 'restart')
      end

      it 'sets restart command for batch 2 when specified' do
        described_class.new.perform({ 'batch' => 2 })

        expect(redis_mock).to have_received(:set).with('zerodha:ws2:command', 'restart')
      end
    end

    it 'can be enqueued with options' do
      Sidekiq::Testing.fake! do
        described_class.jobs.clear
        Sidekiq.redis { |conn| conn.flushdb }

        expect { described_class.perform_async({ 'batch' => 1 }) }.to change(described_class.jobs, :size).by(1)
      end
    end

    it 'stores the correct arguments when enqueued' do
      Sidekiq::Testing.fake! do
        described_class.jobs.clear
        Sidekiq.redis { |conn| conn.flushdb }

        described_class.perform_async({ 'batch' => 1 })

        expect(described_class.jobs.last['args']).to eq([ { 'batch' => 1 } ])
      end
    end
  end
end
