require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe Zerodha::Websocket::StartJob, type: :job do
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
      described_class.new.perform

      expect(Redis).to have_received(:new).with(
        url: ENV.fetch('REDIS_WS_URL', 'redis://localhost:6379/1')
      )
    end

    it 'sets start command for batch 1' do
      described_class.new.perform

      expect(redis_mock).to have_received(:set).with('zerodha:ws1:command', 'start')
    end

    it 'sets start command for batch 2' do
      described_class.new.perform

      expect(redis_mock).to have_received(:set).with('zerodha:ws2:command', 'start')
    end

    it 'sets start commands for all batches' do
      described_class.new.perform

      expect(redis_mock).to have_received(:set).with('zerodha:ws1:command', 'start').once
      expect(redis_mock).to have_received(:set).with('zerodha:ws2:command', 'start').once
    end

    it 'can be enqueued' do
      Sidekiq::Testing.fake! do
        expect { described_class.perform_async }.to change(described_class.jobs, :size).by(1)
      end
    end
  end
end
