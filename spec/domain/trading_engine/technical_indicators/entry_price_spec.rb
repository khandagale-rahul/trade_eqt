require 'rails_helper'

RSpec.describe TradingEngine::TechnicalIndicators::EntryPrice do
  let(:instrument) { create(:instrument) }
  let(:data) { { 'day' => [ { 'close' => 100.0 } ] } }
  let(:entry_prices) { { instrument.id => 95.50 } }
  let(:context) { { indicator_cache: {}, entry_prices: entry_prices } }

  subject { described_class.new(instrument_id: instrument.id, data: data, context: context) }

  describe 'ALLOWED_RULE_TYPES' do
    it 'only allows exit rule type' do
      expect(described_class::ALLOWED_RULE_TYPES).to eq([ :exit ])
    end
  end

  describe '.compute_dependency' do
    it 'sets default close/day dependency' do
      deps = {}
      described_class.compute_dependency('entry_price', [], deps)
      expect(deps[[ 'close', 'day' ]]).to eq(1)
    end

    it 'does not overwrite a higher existing dependency' do
      deps = { [ 'close', 'day' ] => 5 }
      described_class.compute_dependency('entry_price', [], deps)
      expect(deps[[ 'close', 'day' ]]).to eq(5)
    end
  end

  describe '.editor_metadata' do
    it 'returns label, snippet, and documentation' do
      meta = described_class.editor_metadata
      expect(meta[:label]).to eq('entry_price')
      expect(meta[:snippet]).to eq('entry_price()')
      expect(meta[:documentation]).to be_a(String)
    end
  end

  describe '#value' do
    it 'returns the entry price from context' do
      expect(subject.value).to eq(95.50)
    end

    context 'when no entry price exists for this instrument' do
      let(:entry_prices) { {} }

      it 'returns nil' do
        expect(subject.value).to be_nil
      end
    end

    context 'when context has no entry_prices key' do
      let(:context) { { indicator_cache: {} } }

      it 'returns nil' do
        expect(subject.value).to be_nil
      end
    end

    context 'when entry_prices is nil in context' do
      let(:context) { { indicator_cache: {}, entry_prices: nil } }

      it 'returns nil' do
        expect(subject.value).to be_nil
      end
    end
  end
end
