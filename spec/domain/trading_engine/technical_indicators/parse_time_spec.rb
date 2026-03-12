require 'rails_helper'

RSpec.describe TradingEngine::TechnicalIndicators::ParseTime do
  subject { described_class.new }

  describe '.compute_dependency' do
    it 'sets default close/day dependency' do
      deps = {}
      described_class.compute_dependency('parse_time', [], deps)
      expect(deps[[ 'close', 'day' ]]).to eq(1)
    end
  end

  describe '.editor_metadata' do
    it 'returns label, snippet, and documentation' do
      meta = described_class.editor_metadata
      expect(meta[:label]).to eq('parse_time')
      expect(meta[:snippet]).to include('parse_time(')
      expect(meta[:documentation]).to be_a(String)
    end
  end

  describe '#value' do
    it 'returns a Time object' do
      result = subject.value(14, 30)
      expect(result).to be_a(Time)
    end

    it 'sets the hour correctly' do
      result = subject.value(14, 30)
      expect(result.hour).to eq(14)
    end

    it 'uses current date' do
      freeze_time = Time.zone.local(2024, 1, 15, 10, 30, 0)

      travel_to(freeze_time) do
        result = subject.value(14, 30)

        expect(result.year).to eq(2024)
        expect(result.month).to eq(1)
        expect(result.day).to eq(15)
      end
    end

    it 'accepts hour as string' do
      result = subject.value('14', 30)
      expect(result.hour).to eq(14)
    end
  end
end
