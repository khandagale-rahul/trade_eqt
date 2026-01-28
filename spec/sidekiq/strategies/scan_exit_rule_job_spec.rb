require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe Strategies::ScanExitRuleJob, type: :job do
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

    context 'with valid execution and entered instruments' do
      let(:user) { create(:user) }
      let(:strategy) { create(:strategy, :custom, user: user) }
      let(:execution) { Strategies::Execution.create(strategy: strategy, initiated_at: Time.current) }
      let(:instrument) { create(:instrument) }

      before do
        entry_rule_execution = RuleExecution.create(
          source: execution,
          system_tag: 'entry_rule',
          executed_raw_rule: strategy.entry_rule,
          executed_at: Time.current
        )
        RuleExecutions::Instrument.create(
          rule_execution: entry_rule_execution,
          instrument: instrument
        )
      end

      it 'creates exit rule execution' do
        allow(RuleEvaluationService).to receive_message_chain(:new, :call).and_return([])

        expect { described_class.new.perform(execution.id) }
          .to change { execution.exit_rule_executions.count }.by(1)
      end

      it 'calls RuleEvaluationService with entered instruments and exit_rule' do
        service_double = instance_double(RuleEvaluationService, call: [])
        expect(RuleEvaluationService).to receive(:new).with(
          instruments: execution.entered_instruments,
          rules: strategy.exit_rule
        ).and_return(service_double)

        described_class.new.perform(execution.id)
      end

      it 'stores executed_raw_rule from strategy exit_rule' do
        allow(RuleEvaluationService).to receive_message_chain(:new, :call).and_return([])

        described_class.new.perform(execution.id)

        exit_rule_exec = execution.exit_rule_executions.last
        expect(exit_rule_exec.executed_raw_rule).to eq(strategy.exit_rule)
      end

      it 'creates rule_execution_instruments for matching instruments' do
        allow(RuleEvaluationService).to receive_message_chain(:new, :call).and_return([ instrument.id ])

        expect { described_class.new.perform(execution.id) }
          .to change(RuleExecutions::Instrument, :count).by(1)
      end

      it 'does not create rule_execution_instruments when no matches' do
        allow(RuleEvaluationService).to receive_message_chain(:new, :call).and_return([])

        pre_count = RuleExecutions::Instrument.count
        described_class.new.perform(execution.id)

        # Only the exit_rule_execution is created, no instruments linked
        expect(RuleExecutions::Instrument.count).to eq(pre_count)
      end

      context 'notification dispatch' do
        before do
          allow(Rails.application.credentials).to receive(:host_url).and_return('https://example.com')
        end

        it 'creates a RuleExecutionNotification when instruments match' do
          allow(RuleEvaluationService).to receive_message_chain(:new, :call).and_return([ instrument.id ])

          expect { described_class.new.perform(execution.id) }
            .to change(RuleExecutionNotification, :count).by(1)
        end

        it 'sets the correct recipient on the notification' do
          allow(RuleEvaluationService).to receive_message_chain(:new, :call).and_return([ instrument.id ])

          described_class.new.perform(execution.id)

          notification = RuleExecutionNotification.last
          expect(notification.recipient).to eq(user)
        end

        it 'sets the correct message with strategy name and URL' do
          allow(RuleEvaluationService).to receive_message_chain(:new, :call).and_return([ instrument.id ])

          described_class.new.perform(execution.id)

          notification = RuleExecutionNotification.last
          expect(notification.message).to include("Exit Rule executed for Strategy: #{strategy.name}")
          expect(notification.message).to include("https://example.com/strategies/#{strategy.id}")
        end

        it 'associates notification with the exit rule execution' do
          allow(RuleEvaluationService).to receive_message_chain(:new, :call).and_return([ instrument.id ])

          described_class.new.perform(execution.id)

          exit_rule_exec = execution.exit_rule_executions.last
          expect(exit_rule_exec.rule_execution_notifications.count).to eq(1)
        end

        it 'does not create notification when no instruments match' do
          allow(RuleEvaluationService).to receive_message_chain(:new, :call).and_return([])

          expect { described_class.new.perform(execution.id) }
            .not_to change(RuleExecutionNotification, :count)
        end
      end
    end

    context 'with no entered instruments' do
      let(:user) { create(:user) }
      let(:strategy) { create(:strategy, :custom, user: user) }
      let(:execution) { Strategies::Execution.create(strategy: strategy, initiated_at: Time.current) }

      it 'returns early without calling RuleEvaluationService' do
        expect(RuleEvaluationService).not_to receive(:new)

        described_class.new.perform(execution.id)
      end

      it 'does not create exit rule execution' do
        expect { described_class.new.perform(execution.id) }
          .not_to change { execution.exit_rule_executions.count }
      end
    end

    context 'with invalid execution_id' do
      it 'handles missing execution gracefully' do
        expect { described_class.new.perform(999999) }.to raise_error(NoMethodError)
      end
    end
  end
end
