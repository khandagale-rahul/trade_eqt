require 'rails_helper'

RSpec.describe RuleExecutions::Instrument, type: :model do
  describe 'associations' do
    it { should belong_to(:rule_execution) }
    it { should belong_to(:instrument) }
  end

  describe 'creating rule execution instruments' do
    let(:user) { create(:user) }
    let(:screener) { create(:screener, user: user) }
    let(:rule_execution) { create(:rule_execution, source: screener) }
    let(:instrument) { create(:instrument) }

    it 'can create with valid attributes' do
      rule_execution_instrument = RuleExecutions::Instrument.create(
        rule_execution: rule_execution,
        instrument: instrument
      )

      expect(rule_execution_instrument).to be_valid
      expect(rule_execution_instrument.rule_execution).to eq(rule_execution)
      expect(rule_execution_instrument.instrument).to eq(instrument)
    end

    it 'links instruments to rule executions' do
      instrument1 = create(:instrument)
      instrument2 = create(:instrument)

      RuleExecutions::Instrument.create(rule_execution: rule_execution, instrument: instrument1)
      RuleExecutions::Instrument.create(rule_execution: rule_execution, instrument: instrument2)

      expect(rule_execution.instruments).to include(instrument1, instrument2)
    end
  end
end
