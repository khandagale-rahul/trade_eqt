require 'rails_helper'

RSpec.describe Strategies::Execution, type: :model do
  describe 'associations' do
    it { should belong_to(:strategy) }
    it { should have_many(:entry_rule_executions).class_name('RuleExecution').dependent(:destroy) }
    it { should have_many(:exit_rule_executions).class_name('RuleExecution').dependent(:destroy) }
    it { should have_many(:entered_instruments).through(:entry_rule_executions).source(:instruments) }
    it { should have_many(:exited_instruments).through(:exit_rule_executions).source(:instruments) }
  end

  describe '#instruments_pending_exit' do
    let(:user) { create(:user) }
    let(:api_config) { create(:api_configuration, user: user) }
    let(:strategy) { create(:strategy, :custom, :live, user: user, api_configuration: api_config) }
    let(:execution) { create(:strategies_execution, strategy: strategy) }

    let(:order_defaults) do
      { user: user, api_configuration: api_config, strategy: strategy, strategies_execution: execution }
    end

    it 'includes instrument with completed entry order and no exit order' do
      instrument = create(:instrument, :tradeable)
      create(:order, :completed, **order_defaults, instrument: instrument)

      expect(execution.instruments_pending_exit).to include(instrument)
    end

    it 'excludes instrument with pending entry order' do
      instrument = create(:instrument, :tradeable)
      create(:order, **order_defaults, instrument: instrument, status: "pending")

      expect(execution.instruments_pending_exit).not_to include(instrument)
    end

    it 'excludes instrument with rejected entry order' do
      instrument = create(:instrument, :tradeable)
      create(:order, :rejected, **order_defaults, instrument: instrument)

      expect(execution.instruments_pending_exit).not_to include(instrument)
    end

    it 'excludes instrument with cancelled entry order and zero filled quantity' do
      instrument = create(:instrument, :tradeable)
      create(:order, :cancelled, **order_defaults, instrument: instrument, filled_quantity: 0)

      expect(execution.instruments_pending_exit).not_to include(instrument)
    end

    it 'includes instrument with cancelled entry order and partial fill' do
      instrument = create(:instrument, :tradeable)
      create(:order, :cancelled, **order_defaults, instrument: instrument, filled_quantity: 5)

      expect(execution.instruments_pending_exit).to include(instrument)
    end

    it 'excludes instrument with completed entry and active exit order' do
      instrument = create(:instrument, :tradeable)
      entry_order = create(:order, :completed, **order_defaults, instrument: instrument)
      create(:order, :placed, :sell, **order_defaults, instrument: instrument, parent_order_id: entry_order.id)

      expect(execution.instruments_pending_exit).not_to include(instrument)
    end

    it 'includes instrument with completed entry and rejected exit order' do
      instrument = create(:instrument, :tradeable)
      entry_order = create(:order, :completed, **order_defaults, instrument: instrument)
      create(:order, :rejected, :sell, **order_defaults, instrument: instrument, parent_order_id: entry_order.id)

      expect(execution.instruments_pending_exit).to include(instrument)
    end

    it 'includes instrument with completed entry and cancelled exit order' do
      instrument = create(:instrument, :tradeable)
      entry_order = create(:order, :completed, **order_defaults, instrument: instrument)
      create(:order, :cancelled, :sell, **order_defaults, instrument: instrument, parent_order_id: entry_order.id)

      expect(execution.instruments_pending_exit).to include(instrument)
    end

    it 'returns empty when no orders exist' do
      expect(execution.instruments_pending_exit).to be_empty
    end

    it 'excludes instrument with a completed SL exit order (position already closed by stop-loss)' do
      instrument = create(:instrument, :tradeable)
      entry_order = create(:order, :completed, **order_defaults, instrument: instrument)
      create(:order, :completed, :sell, **order_defaults, instrument: instrument,
             parent_order_id: entry_order.id, stop_loss: true, order_type: "sl_m", trigger_price: 196.0)

      expect(execution.instruments_pending_exit).not_to include(instrument)
    end

    it 'includes instrument that has only an active SL exit order (no rule-based exit)' do
      instrument = create(:instrument, :tradeable)
      entry_order = create(:order, :completed, **order_defaults, instrument: instrument)
      create(:order, :placed, :sell, **order_defaults, instrument: instrument,
             parent_order_id: entry_order.id, stop_loss: true, order_type: "sl_m", trigger_price: 196.0)

      expect(execution.instruments_pending_exit).to include(instrument)
    end

    it 'excludes instrument with an active rule-based (non-SL) exit order' do
      instrument = create(:instrument, :tradeable)
      entry_order = create(:order, :completed, **order_defaults, instrument: instrument)
      create(:order, :placed, :sell, **order_defaults, instrument: instrument,
             parent_order_id: entry_order.id, stop_loss: false)

      expect(execution.instruments_pending_exit).not_to include(instrument)
    end

    it 'handles mixed scenario correctly' do
      filled_instrument = create(:instrument, :tradeable)
      create(:order, :completed, **order_defaults, instrument: filled_instrument)

      rejected_entry = create(:instrument, :tradeable)
      create(:order, :rejected, **order_defaults, instrument: rejected_entry)

      already_exited = create(:instrument, :tradeable)
      entry_order = create(:order, :completed, **order_defaults, instrument: already_exited)
      create(:order, :completed, :sell, **order_defaults, instrument: already_exited, parent_order_id: entry_order.id)

      retry_exit = create(:instrument, :tradeable)
      retry_entry = create(:order, :completed, **order_defaults, instrument: retry_exit)
      create(:order, :rejected, :sell, **order_defaults, instrument: retry_exit, parent_order_id: retry_entry.id)

      result = execution.instruments_pending_exit
      expect(result).to include(filled_instrument, retry_exit)
      expect(result).not_to include(rejected_entry, already_exited)
    end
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
        executed_raw_rule: 'entry rule'
      )

      exit_rule = RuleExecution.create(
        source: execution,
        system_tag: 'exit_rule',
        executed_raw_rule: 'exit rule'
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
        executed_raw_rule: 'entry rule'
      )
      RuleExecutions::Instrument.create(rule_execution: entry_rule, instrument: instrument)

      exit_rule = RuleExecution.create(
        source: execution,
        system_tag: 'exit_rule',
        executed_raw_rule: 'exit rule'
      )
      RuleExecutions::Instrument.create(rule_execution: exit_rule, instrument: instrument)

      execution.reload
      expect(execution.entered_instruments).to include(instrument)
      expect(execution.exited_instruments).to include(instrument)
    end
  end
end
