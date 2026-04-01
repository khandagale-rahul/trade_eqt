require 'rails_helper'

RSpec.describe Screener, type: :model do
  describe 'associations' do
    it { should belong_to(:user) }
    it { should have_one(:rule_execution).dependent(:destroy) }
    it { should have_many(:rule_executions_instruments).through(:rule_execution) }
    it { should have_many(:instruments).through(:rule_executions_instruments) }
  end

  describe 'validations' do
    let(:user) { create(:user) }

    context 'with valid raw_rules' do
      it 'passes validation' do
        allow(TradingEngine::Rules::Parser).to receive(:parse).and_return(double('AST'))
        allow(TradingEngine::Rules::Validator).to receive(:call).and_return(true)

        screener = build(:screener, user: user, raw_rules: 'close > 100')
        expect(screener).to be_valid
      end
    end

    context 'with invalid raw_rules' do
      it 'fails validation when parser raises error' do
        allow(TradingEngine::Rules::Parser).to receive(:parse)
          .and_raise(StandardError, 'Defined rules are are not following Guidelines')

        screener = build(:screener, user: user, raw_rules: 'invalid rule')
        expect(screener).not_to be_valid
        expect(screener.errors[:base]).to include('Defined rules are are not following Guidelines')
      end

      it 'fails validation when validator raises error' do
        allow(TradingEngine::Rules::Parser).to receive(:parse).and_return(double('AST'))
        allow(TradingEngine::Rules::Validator).to receive(:call)
          .and_raise(StandardError, 'Defined rules are are not following Guidelines')

        screener = build(:screener, user: user, raw_rules: 'invalid rule')
        expect(screener).not_to be_valid
        expect(screener.errors[:base]).to include('Defined rules are are not following Guidelines')
      end
    end
  end
end
