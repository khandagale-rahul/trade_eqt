require 'rails_helper'

RSpec.describe Strategies::Executions::ExitRuleService do
  let(:instrument) { create(:instrument, symbol: 'RELIANCE') }

  describe '#call' do
    context 'with valid rules that return true' do
      it 'returns true for matching condition' do
        service = described_class.new(
          instrument: instrument,
          exit_rule: "symbol == 'RELIANCE'"
        )

        expect(service.call).to be true
      end

      it 'returns true for complex conditions' do
        service = described_class.new(
          instrument: instrument,
          exit_rule: "symbol.include?('REL')"
        )

        expect(service.call).to be true
      end
    end

    context 'with valid rules that return false' do
      it 'returns false for non-matching condition' do
        service = described_class.new(
          instrument: instrument,
          exit_rule: "symbol == 'TCS'"
        )

        expect(service.call).to be false
      end
    end

    context 'with truthy but non-true values' do
      it 'returns false for truthy non-true values' do
        service = described_class.new(
          instrument: instrument,
          exit_rule: "'RELIANCE'"
        )

        expect(service.call).to be false
      end

      it 'returns false for hashes' do
        service = described_class.new(
          instrument: instrument,
          exit_rule: "{ key: 'value' }"
        )

        expect(service.call).to be false
      end
    end

    context 'with invalid rules' do
      it 'returns false for runtime errors' do
        service = described_class.new(
          instrument: instrument,
          exit_rule: "undefined_method_xyz"
        )

        expect(service.call).to be false
      end
    end

    context 'with whitespace in rules' do
      it 'handles rules with extra whitespace' do
        service = described_class.new(
          instrument: instrument,
          exit_rule: "  symbol  ==  'RELIANCE'  "
        )

        expect(service.call).to be true
      end

      it 'handles multiline rules' do
        service = described_class.new(
          instrument: instrument,
          exit_rule: "symbol ==\n'RELIANCE'"
        )

        expect(service.call).to be true
      end
    end
  end
end
