require 'rails_helper'

RSpec.describe TradingEngine::TechnicalIndicators::Registry do
  describe '.names' do
    it 'returns array of indicator names' do
      names = described_class.names

      expect(names).to be_an(Array)
      expect(names).to include('close')
      expect(names).to include('open')
      expect(names).to include('high')
      expect(names).to include('low')
    end

    it 'excludes base and registry' do
      names = described_class.names

      expect(names).not_to include('base')
      expect(names).not_to include('registry')
    end

    it 'returns sorted names' do
      names = described_class.names

      expect(names).to eq(names.sort)
    end
  end

  describe '.include?' do
    it 'returns true for registered indicators' do
      expect(described_class.include?('close')).to be true
      expect(described_class.include?(:close)).to be true
    end

    it 'returns false for unregistered indicators' do
      expect(described_class.include?('unknown')).to be false
    end
  end

  describe '.class_for' do
    it 'returns class for registered indicator' do
      expect(described_class.class_for('close')).to eq(TradingEngine::TechnicalIndicators::Close)
      expect(described_class.class_for('open')).to eq(TradingEngine::TechnicalIndicators::Open)
    end

    it 'returns nil for unregistered indicator' do
      expect(described_class.class_for('unknown')).to be_nil
    end
  end

  describe '.editor_suggestions' do
    it 'returns an array of suggestion hashes' do
      suggestions = described_class.editor_suggestions
      expect(suggestions).to be_an(Array)
      expect(suggestions).not_to be_empty
    end

    it 'includes label, snippet, and documentation for each suggestion' do
      described_class.editor_suggestions.each do |s|
        expect(s).to include(:label, :snippet, :documentation)
      end
    end

    it 'includes all known indicators that have metadata' do
      labels = described_class.editor_suggestions.map { |s| s[:label] }
      expect(labels).to include('close', 'open', 'high', 'low', 'ltp', 'sma', 'ema', 'current_time', 'parse_time')
    end
  end

  describe '.reload!' do
    it 'reloads the indicator names' do
      original_names = described_class.names.dup
      described_class.reload!
      reloaded_names = described_class.names

      expect(reloaded_names).to eq(original_names)
    end

    it 'keeps .include? and .class_for consistent after reload' do
      described_class.reload!
      expect(described_class.include?('close')).to be true
      expect(described_class.class_for('close')).to eq(TradingEngine::TechnicalIndicators::Close)
    end
  end

  describe 'INDICATOR_CLASSES constant' do
    it 'does not define a static INDICATOR_CLASSES constant' do
      expect(described_class.const_defined?(:INDICATOR_CLASSES)).to be false
    end
  end
end
