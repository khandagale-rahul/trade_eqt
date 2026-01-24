require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe Strategies::ScheduleExecutionJob, type: :job do
  describe '#perform' do
    it 'includes Sidekiq::Job' do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    it 'executes without error' do
      expect { described_class.new.perform }.not_to raise_error
    end

    it 'can be enqueued' do
      Sidekiq::Testing.fake! do
        expect { described_class.perform_async }.to change(described_class.jobs, :size).by(1)
      end
    end
  end
end
