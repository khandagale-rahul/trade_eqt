require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe MarketData::Maintenance::FlushTickStreamJob, type: :job do
  describe '#perform' do
    let(:redis_mock) { instance_double(Redis) }
    let(:job_logger) { instance_double(Logger) }

    before do
      allow(TradeEqt).to receive(:redis_stream).and_return(redis_mock)
      allow_any_instance_of(described_class).to receive(:job_logger).and_return(job_logger)
      allow(job_logger).to receive(:info)
    end

    it 'includes Sidekiq::Job' do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    context 'when stream has entries' do
      before do
        allow(redis_mock).to receive(:xlen).and_return(500_000)
        allow(redis_mock).to receive(:xtrim).and_return(500_000)
      end

      it 'flushes the entire stream' do
        described_class.new.perform

        expect(redis_mock).to have_received(:xtrim).with('stream:ticks', 0)
      end
    end

    context 'when stream is already empty' do
      before do
        allow(redis_mock).to receive(:xlen).and_return(0)
      end

      it 'skips flush' do
        expect(redis_mock).not_to receive(:xtrim)

        described_class.new.perform
      end

      it 'logs that stream is empty' do
        described_class.new.perform

        expect(job_logger).to have_received(:info).with("Stream already empty, skipping flush")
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
