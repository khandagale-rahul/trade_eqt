require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe Strategies::ScheduleExecutionJob, type: :job do
  describe '#perform' do
    it 'includes Sidekiq::Job' do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    it 'can be enqueued' do
      Sidekiq::Testing.fake! do
        described_class.jobs.clear
        Sidekiq.redis { |conn| conn.flushdb }

        expect { described_class.perform_async }.to change(described_class.jobs, :size).by(1)
      end
    end

    context 'when market is closed' do
      before do
        allow(TradingDay).to receive(:active?).and_return(false)
      end

      it 'does not create any executions' do
        user = create(:user)
        api_config = create(:api_configuration, user: user)
        create(:strategy, :custom, :simulation, user: user, api_configuration: api_config)

        expect { described_class.new.perform }.not_to change(Strategies::Execution, :count)
      end

      it 'logs warning message' do
        job = described_class.new
        allow(job).to receive(:jid).and_return("test-jid")

        expect(job.job_logger).to receive(:warn).with("Market session is closed")

        job.perform
      end
    end

    context 'with active strategies' do
      before do
        allow(TradingDay).to receive(:active?).and_return(true)
      end
      let(:user) { create(:user) }
      let(:api_config) { create(:api_configuration, user: user) }
      let!(:deployed_strategy) { create(:strategy, :custom, :simulation, user: user, api_configuration: api_config) }
      let!(:draft_strategy) { create(:strategy, :custom, user: user, status: :draft) }

      around do |example|
        travel_to Date.current.noon do
          example.run
        end
      end

      it 'creates execution for active strategies only' do
        expect { described_class.new.perform }.to change(Strategies::Execution, :count).by(1)
      end

      it 'reuses existing todays_execution' do
        Strategies::Execution.create(strategy: deployed_strategy, initiated_at: Time.current)

        expect { described_class.new.perform }.not_to change(Strategies::Execution, :count)
      end

      it 'enqueues entry and exit rule jobs' do
        Sidekiq::Testing.fake! do
          described_class.new.perform

          expect(Strategies::ScanEntryRuleJob.jobs.size).to eq(1)
          expect(Strategies::ScanExitRuleJob.jobs.size).to eq(1)
        end
      end

      it 'passes execution id to scan jobs' do
        Sidekiq::Testing.fake! do
          described_class.new.perform

          execution = Strategies::Execution.last
          expect(Strategies::ScanEntryRuleJob.jobs.first['args']).to eq([ execution.id ])
          expect(Strategies::ScanExitRuleJob.jobs.first['args']).to eq([ execution.id ])
        end
      end

      context 'when user has reached the daily order limit' do
        before do
          allow_any_instance_of(User).to receive(:can_place_order_today?).and_return(false)
        end

        it 'does not enqueue entry rule job' do
          Sidekiq::Testing.fake! do
            described_class.new.perform

            expect(Strategies::ScanEntryRuleJob.jobs.size).to eq(0)
          end
        end

        it 'still enqueues exit rule job' do
          Sidekiq::Testing.fake! do
            described_class.new.perform

            expect(Strategies::ScanExitRuleJob.jobs.size).to eq(1)
          end
        end
      end
    end

    context 'with no active strategies' do
      it 'does not create any executions' do
        expect { described_class.new.perform }.not_to change(Strategies::Execution, :count)
      end

      it 'does not enqueue any scan jobs' do
        Sidekiq::Testing.fake! do
          described_class.new.perform

          expect(Strategies::ScanEntryRuleJob.jobs.size).to eq(0)
          expect(Strategies::ScanExitRuleJob.jobs.size).to eq(0)
        end
      end
    end
  end
end
