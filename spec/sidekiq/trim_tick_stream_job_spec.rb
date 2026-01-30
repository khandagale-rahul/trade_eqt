require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe TrimTickStreamJob, type: :job do
  describe '#perform' do
    let(:redis_mock) { instance_double(Redis) }
    let(:job_logger) { instance_double(Logger) }

    before do
      allow(TradeEqt).to receive(:redis).and_return(redis_mock)
      allow(redis_mock).to receive(:xtrim).and_return(0)
      allow(redis_mock).to receive(:xlen).and_return(1_000_000)
      allow_any_instance_of(described_class).to receive(:job_logger).and_return(job_logger)
      allow(job_logger).to receive(:info)
    end

    it 'includes Sidekiq::Job' do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    it 'trims the tick stream to 1 million entries' do
      described_class.new.perform

      expect(redis_mock).to have_received(:xtrim).with(
        'stream:ticks',
        1_000_000,
        approximate: true
      )
    end

    it 'uses approximate trimming for performance' do
      described_class.new.perform

      expect(redis_mock).to have_received(:xtrim).with(
        anything,
        anything,
        hash_including(approximate: true)
      )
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
