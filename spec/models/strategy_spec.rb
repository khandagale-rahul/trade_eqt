require 'rails_helper'

RSpec.describe Strategy, type: :model do
  describe 'associations' do
    it { should belong_to(:user) }
    it { should belong_to(:screener).optional }
    it { should have_one(:todays_execution).class_name('Strategies::Execution') }
    it { should have_many(:executions).class_name('Strategies::Execution').dependent(:destroy) }
    it { should accept_nested_attributes_for(:pre_rule_execution) }
  end

  describe 'state machine' do
    let(:strategy) { create(:strategy, :custom, user: create(:user)) }

    it 'has draft as initial state' do
      expect(strategy.status).to eq('draft')
    end

    describe 'deploy event' do
      it 'transitions from draft to deployed' do
        strategy.deploy
        expect(strategy.status).to eq('deployed')
      end

      it 'transitions from inactive to deployed' do
        strategy.update(status: :inactive)
        strategy.deploy
        expect(strategy.status).to eq('deployed')
      end
    end

    describe 'deactivate event' do
      it 'transitions from deployed to inactive' do
        strategy.deploy
        strategy.deactivate
        expect(strategy.status).to eq('inactive')
      end
    end
  end

  describe 'validations' do
    context 'when screener_based' do
      let(:strategy) { build(:strategy, :screener_based, user: create(:user)) }

      it { expect(strategy).to validate_presence_of(:screener_id) }
      it { expect(strategy).to validate_presence_of(:run_screener_at) }
    end

    context 'when custom' do
      let(:strategy) { build(:strategy, pre_scan_type: 'custom', user: create(:user)) }

      it 'validates presence of pre_rule_execution' do
        expect(strategy).to validate_presence_of(:pre_rule_execution)
      end
    end
  end

  describe '#is_custom?' do
    it 'returns true when pre_scan_type is custom' do
      strategy = build(:strategy, pre_scan_type: 'custom')
      expect(strategy.is_custom?).to be true
    end

    it 'returns false when pre_scan_type is not custom' do
      strategy = build(:strategy, pre_scan_type: 'screener_based')
      expect(strategy.is_custom?).to be false
    end
  end

  describe '#is_screener_based?' do
    it 'returns true when pre_scan_type is screener_based' do
      strategy = build(:strategy, pre_scan_type: 'screener_based')
      expect(strategy.is_screener_based?).to be true
    end

    it 'returns false when pre_scan_type is not screener_based' do
      strategy = build(:strategy, pre_scan_type: 'custom')
      expect(strategy.is_screener_based?).to be false
    end
  end

  describe '#instruments_to_scan' do
    let(:user) { create(:user) }
    let(:instrument1) { create(:instrument, :tradeable) }
    let(:instrument2) { create(:instrument, :tradeable) }

    context 'when custom' do
      it 'returns instruments from pre_rule_execution' do
        strategy = create(:strategy, :custom, user: user)
        RuleExecutions::Instrument.create(rule_execution: strategy.pre_rule_execution, instrument: instrument1)
        RuleExecutions::Instrument.create(rule_execution: strategy.pre_rule_execution, instrument: instrument2)

        expect(strategy.instruments_to_scan).to include(instrument1, instrument2)
      end
    end

    context 'when screener_based' do
      it 'returns instruments from screener' do
        screener = create(:screener, user: user)
        rule_execution = RuleExecution.create(
          source: screener,
          system_tag: 'screener_rule',
          executed_raw_rule: 'rule',
          executed_at: Time.current
        )
        RuleExecutions::Instrument.create(rule_execution: rule_execution, instrument: instrument1)

        strategy = create(:strategy, :screener_based, screener: screener, run_screener_at: Time.current, user: user)

        expect(strategy.instruments_to_scan).to include(instrument1)
      end
    end

    context 'when neither custom nor screener_based' do
      it 'returns empty relation' do
        strategy = build(:strategy, pre_scan_type: nil, user: user)
        expect(strategy.instruments_to_scan).to be_empty
      end
    end
  end

  describe '#todays_execution' do
    let(:user) { create(:user) }
    let(:strategy) { create(:strategy, :custom, user: user) }

    around do |example|
      # Use noon local time to ensure date is same in both UTC and local timezone
      travel_to Date.current.noon do
        example.run
      end
    end

    it 'returns execution initiated today' do
      todays = Strategies::Execution.create(strategy: strategy, initiated_at: Time.current)
      Strategies::Execution.create(strategy: strategy, initiated_at: 1.day.ago)

      strategy.reload
      expect(strategy.todays_execution).to eq(todays)
    end

    it 'returns nil when no execution initiated today' do
      Strategies::Execution.create(strategy: strategy, initiated_at: 1.day.ago)

      strategy.reload
      expect(strategy.todays_execution).to be_nil
    end
  end

  describe '#clear_redundant_pre_scan_data' do
    let(:user) { create(:user) }
    let(:screener) { create(:screener, user: user) }

    context 'when custom' do
      it 'clears screener_id and run_screener_at' do
        strategy = create(:strategy,
                         :custom,
                         screener: screener,
                         run_screener_at: Time.zone.now,
                         user: user)
        expect(strategy.screener_id).to be_nil
        expect(strategy.run_screener_at).to be_nil
      end
    end

    context 'when screener_based' do
      it 'clears pre_rule_execution' do
        strategy = create(:strategy,
                         :screener_based,
                         screener: screener,
                         run_screener_at: Time.zone.now,
                         user: user)
        expect(strategy.pre_rule_execution).to be_nil
      end
    end
  end
end
