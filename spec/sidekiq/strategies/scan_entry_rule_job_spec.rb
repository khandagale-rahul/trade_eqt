require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe Strategies::ScanEntryRuleJob, type: :job do
  describe '#perform' do
    it 'includes Sidekiq::Job' do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    it 'can be enqueued' do
      Sidekiq::Testing.fake! do
        described_class.jobs.clear
        Sidekiq.redis { |conn| conn.flushdb }

        expect { described_class.perform_async(1) }.to change(described_class.jobs, :size).by(1)
      end
    end

    context 'with valid execution and instruments to scan' do
      let(:user) { create(:user) }
      let(:strategy) { create(:strategy, :custom, user: user) }
      let(:execution) { Strategies::Execution.create(strategy: strategy, initiated_at: Time.current) }
      let(:instrument) { create(:instrument, :tradeable) }

      around do |example|
        # Freeze time to 10 AM to ensure the job runs (it returns early after 3 PM)
        travel_to(Time.zone.local(2024, 1, 15, 10, 0, 0)) do
          example.run
        end
      end

      before do
        RuleExecutions::Instrument.create(
          rule_execution: strategy.pre_rule_execution,
          instrument: instrument
        )
      end

      it 'creates entry rule execution' do
        allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([])

        expect { described_class.new.perform(execution.id) }
          .to change { execution.entry_rule_executions.count }.by(1)
      end

      it 'calls TradingEngine::Rules::Evaluation with strategy instruments and entry_rule' do
        service_double = instance_double(TradingEngine::Rules::Evaluation, call: [])
        expect(TradingEngine::Rules::Evaluation).to receive(:new).with(
          instrument_ids: strategy.instruments_to_scan.distinct.ids,
          rules: strategy.entry_rule
        ).and_return(service_double)

        described_class.new.perform(execution.id)
      end

      it 'stores executed_raw_rule from strategy entry_rule' do
        allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([])

        described_class.new.perform(execution.id)

        entry_rule_exec = execution.entry_rule_executions.last
        expect(entry_rule_exec.executed_raw_rule).to eq(strategy.entry_rule)
      end

      it 'creates rule_execution_instruments for matching instruments' do
        allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([ instrument.id ])

        expect { described_class.new.perform(execution.id) }
          .to change(RuleExecutions::Instrument, :count).by(1)
      end

      it 'does not create rule_execution_instruments when no matches' do
        allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([])

        pre_count = RuleExecutions::Instrument.count
        described_class.new.perform(execution.id)

        # Only the entry_rule_execution is created, no instruments linked
        expect(RuleExecutions::Instrument.count).to eq(pre_count)
      end

      context 'notification dispatch' do
        before do
          allow(Rails.application.credentials).to receive(:host_url).and_return('https://example.com')
        end

        it 'creates a RuleExecutionNotification when instruments match' do
          allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([ instrument.id ])

          expect { described_class.new.perform(execution.id) }
            .to change(RuleExecutionNotification, :count).by(1)
        end

        it 'sets the correct recipient on the notification' do
          allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([ instrument.id ])

          described_class.new.perform(execution.id)

          notification = RuleExecutionNotification.last
          expect(notification.recipient).to eq(user)
        end

        it 'sets the correct message with strategy name and URL' do
          allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([ instrument.id ])

          described_class.new.perform(execution.id)

          notification = RuleExecutionNotification.last
          expect(notification.message).to include("Entry Rule executed for Strategy: #{strategy.name}")
          expect(notification.message).to include("https://example.com/strategies/#{strategy.id}")
        end

        it 'associates notification with the entry rule execution' do
          allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([ instrument.id ])

          described_class.new.perform(execution.id)

          entry_rule_exec = execution.entry_rule_executions.last
          expect(entry_rule_exec.rule_execution_notifications.count).to eq(1)
        end

        it 'does not create notification when no instruments match' do
          allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([])

          expect { described_class.new.perform(execution.id) }
            .not_to change(RuleExecutionNotification, :count)
        end
      end
    end

    context 'with no instruments to scan' do
      let(:user) { create(:user) }
      let(:screener) { create(:screener, user: user) }
      let(:strategy) { create(:strategy, :screener_based, user: user, screener: screener, run_screener_at: Time.current) }
      let(:execution) { Strategies::Execution.create(strategy: strategy, initiated_at: Time.current) }

      it 'returns early without calling TradingEngine::Rules::Evaluation' do
        expect(TradingEngine::Rules::Evaluation).not_to receive(:new)

        described_class.new.perform(execution.id)
      end

      it 'does not create entry rule execution' do
        expect { described_class.new.perform(execution.id) }
          .not_to change { execution.entry_rule_executions.count }
      end
    end

    context 'with invalid execution_id' do
      around do |example|
        travel_to(Time.zone.local(2024, 1, 15, 10, 0, 0)) do
          example.run
        end
      end

      it 'raises ActiveRecord::RecordNotFound' do
        expect { described_class.new.perform(999999) }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    context 'auto order execution' do
      let(:user) { create(:user) }
      let(:instrument) { create(:instrument, :tradeable) }

      around do |example|
        travel_to(Time.zone.local(2024, 1, 15, 10, 0, 0)) do
          example.run
        end
      end

      before do
        allow(Rails.application.credentials).to receive(:host_url).and_return('https://example.com')
      end

      context 'when strategy is live' do
        let(:api_config) { create(:api_configuration, user: user) }
        let(:strategy) { create(:strategy, :custom, :live, user: user, api_configuration: api_config) }
        let(:execution) { Strategies::Execution.create(strategy: strategy, initiated_at: Time.current) }

        before do
          RuleExecutions::Instrument.create(
            rule_execution: strategy.pre_rule_execution,
            instrument: instrument
          )
        end

        it 'enqueues StrategyExecutionJob' do
          allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([ instrument.id ])

          Sidekiq::Testing.fake! do
            Orders::StrategyExecutionJob.jobs.clear
            described_class.new.perform(execution.id)
            expect(Orders::StrategyExecutionJob.jobs.size).to eq(1)
          end
        end
      end

      context 'when strategy is simulation' do
        let(:api_config) { create(:api_configuration, user: user) }
        let(:strategy) { create(:strategy, :custom, :simulation, user: user, api_configuration: api_config) }
        let(:execution) { Strategies::Execution.create(strategy: strategy, initiated_at: Time.current) }

        before do
          RuleExecutions::Instrument.create(
            rule_execution: strategy.pre_rule_execution,
            instrument: instrument
          )
        end

        it 'enqueues StrategyExecutionJob for simulation mode' do
          allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([ instrument.id ])

          Sidekiq::Testing.fake! do
            Orders::StrategyExecutionJob.jobs.clear
            described_class.new.perform(execution.id)
            expect(Orders::StrategyExecutionJob.jobs.size).to eq(1)
          end
        end
      end

      context 'when strategy is draft' do
        let(:strategy) { create(:strategy, :custom, user: user) }
        let(:execution) { Strategies::Execution.create(strategy: strategy, initiated_at: Time.current) }

        before do
          RuleExecutions::Instrument.create(
            rule_execution: strategy.pre_rule_execution,
            instrument: instrument
          )
        end

        it 'does not enqueue StrategyExecutionJob' do
          allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([ instrument.id ])

          Sidekiq::Testing.fake! do
            Orders::StrategyExecutionJob.jobs.clear
            described_class.new.perform(execution.id)
            expect(Orders::StrategyExecutionJob.jobs.size).to eq(0)
          end
        end
      end
    end

    context 'market hours guard' do
      let(:user) { create(:user) }
      let(:strategy) { create(:strategy, :custom, user: user) }
      let(:execution) { Strategies::Execution.create(strategy: strategy, initiated_at: Time.current) }
      let(:instrument) { create(:instrument, :tradeable) }

      before do
        RuleExecutions::Instrument.create(
          rule_execution: strategy.pre_rule_execution,
          instrument: instrument
        )
      end

      it 'skips scan after 3 PM IST' do
        travel_to(Time.zone.local(2024, 1, 15, 15, 30, 0)) do
          expect(TradingEngine::Rules::Evaluation).not_to receive(:new)
          described_class.new.perform(execution.id)
        end
      end

      it 'runs scan before 3 PM IST' do
        travel_to(Time.zone.local(2024, 1, 15, 14, 59, 0)) do
          allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([])
          expect { described_class.new.perform(execution.id) }
            .to change { execution.entry_rule_executions.count }.by(1)
        end
      end
    end
  end
end
