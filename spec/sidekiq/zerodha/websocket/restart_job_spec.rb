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

    it 'connects to the WebSocket Redis instance' do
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

    it 'can be enqueued with options' do
      Sidekiq::Testing.fake! do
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
