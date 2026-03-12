require 'rails_helper'

RSpec.describe TradingEngine::TechnicalIndicators::CurrentTime do
  subject { described_class.new }

  describe '.compute_dependency' do
    it 'sets default close/day dependency' do
      deps = {}
      described_class.compute_dependency('current_time', [], deps)
      expect(deps[[ 'close', 'day' ]]).to eq(1)
    end
  end

  describe '.editor_metadata' do
    it 'returns label, snippet, and documentation' do
      meta = described_class.editor_metadata
      expect(meta[:label]).to eq('current_time')
      expect(meta[:snippet]).to eq('current_time()')
      expect(meta[:documentation]).to be_a(String)
    end
  end

  describe '#value' do
    it 'returns current time' do
      freeze_time = Time.zone.local(2024, 1, 15, 10, 30, 0)

      travel_to(freeze_time) do
        expect(subject.value).to be_within(1.second).of(freeze_time)
      end
    end

    it 'returns Time object' do
      expect(subject.value).to be_a(Time)
    end
  end
end
