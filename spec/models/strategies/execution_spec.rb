require 'rails_helper'

RSpec.describe Strategies::Execution, type: :model do
  describe 'associations' do
    it { should belong_to(:strategy) }
    it { should have_many(:entry_rule_executions).class_name('RuleExecution').dependent(:destroy) }
    it { should have_many(:exit_rule_executions).class_name('RuleExecution').dependent(:destroy) }
    it { should have_many(:entered_instruments).through(:entry_rule_executions).source(:instruments) }
    it { should have_many(:exited_instruments).through(:exit_rule_executions).source(:instruments) }
  end

  describe 'creating strategy executions' do
    let(:user) { create(:user) }
    let(:strategy) { create(:strategy, user: user, pre_scan_type: 'screener_based', screener: create(:screener, user: user), run_screener_at: Time.current) }

    it 'can create with valid attributes' do
      execution = Strategies::Execution.create(strategy: strategy)

      expect(execution).to be_valid
      expect(execution.strategy).to eq(strategy)
    end

    it 'can have associated rule executions' do
      execution = create(:strategies_execution, strategy: strategy)

      entry_rule = RuleExecution.create(
        source: execution,
        system_tag: 'entry_rule',
        executed_raw_rule: 'entry rule',
        executed_at: Time.current
      )

      exit_rule = RuleExecution.create(
        source: execution,
        system_tag: 'exit_rule',
        executed_raw_rule: 'exit rule',
        executed_at: Time.current
      )

      execution.reload
      expect(execution.entry_rule_executions).to include(entry_rule)
      expect(execution.exit_rule_executions).to include(exit_rule)
    end

    it 'can access instruments through rule executions' do
      execution = create(:strategies_execution, strategy: strategy)
      instrument = create(:instrument)

      entry_rule = RuleExecution.create(
        source: execution,
        system_tag: 'entry_rule',
        executed_raw_rule: 'entry rule',
        executed_at: Time.current
      )
      RuleExecutions::Instrument.create(rule_execution: entry_rule, instrument: instrument)

      exit_rule = RuleExecution.create(
        source: execution,
        system_tag: 'exit_rule',
        executed_raw_rule: 'exit rule',
        executed_at: Time.current
      )
      RuleExecutions::Instrument.create(rule_execution: exit_rule, instrument: instrument)

      execution.reload
      expect(execution.entered_instruments).to include(instrument)
      expect(execution.exited_instruments).to include(instrument)
    end
  end
end
