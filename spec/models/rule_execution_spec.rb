require 'rails_helper'

RSpec.describe RuleExecution, type: :model do
  describe 'associations' do
    it { should belong_to(:source) }
    it { should have_many(:rule_executions_instruments).class_name('RuleExecutions::Instrument').dependent(:delete_all) }
    it { should have_many(:instruments).through(:rule_executions_instruments) }
    it { should have_many(:rule_execution_notifications).dependent(:destroy) }
  end

  describe 'timestamps' do
    before do
      allow(TradingEngine::Rules::Parser).to receive(:parse).and_return(double('AST'))
      allow(TradingEngine::Rules::Validator).to receive(:call).and_return(true)
    end

    it 'sets created_at on create' do
      user = User.create!(
        email_address: 'rule_exec_test@example.com',
        password: 'ValidPassword123!',
        full_name: 'Test User'
      )

      screener = Screener.new(user: user, name: 'Test Screener', raw_rules: 'close > 100')
      screener.save(validate: false)

      freeze_time = Time.zone.parse('2024-01-15 10:00:00')
      travel_to(freeze_time) do
        rule_execution = RuleExecution.create!(
          source: screener,
          executed_raw_rule: 'close > 100',
          system_tag: 'test'
        )
        expect(rule_execution.created_at).to be_within(1.second).of(freeze_time)
      end
    end
  end
end
