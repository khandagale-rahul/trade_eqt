require 'rails_helper'

RSpec.describe TechnicalIndicators::Open do
  let(:instrument) { create(:instrument) }
  let(:candle_0) { double('candle_0', open: 100.0) }
  let(:candle_1) { double('candle_1', open: 95.0) }
  let(:candle_2) { double('candle_2', open: 90.0) }
  let(:data) { { 'day' => [ candle_0, candle_1, candle_2 ] } }
  let(:context) { { indicator_cache: {} } }

  subject { described_class.new(instrument_id: instrument.id, data: data, context: context) }

  describe '#value' do
    it 'returns opening price for current candle' do
      expect(subject.value('day', 0)).to eq(100.0)
    end

    it 'returns opening price for previous candle' do
      expect(subject.value('day', 1)).to eq(95.0)
    end

    it 'returns opening price for older candle' do
      expect(subject.value('day', 2)).to eq(90.0)
    end

    it 'defaults candle_number to 0' do
      expect(subject.value('day')).to eq(100.0)
    end

    it 'caches the result' do
      subject.value('day', 0)
      subject.value('day', 0)

      expect(context[:indicator_cache]["#{instrument.id}:open:day:0"]).to eq(100.0)
    end

    it 'normalizes interval to string' do
      symbol_data = { 'day' => [ candle_0 ] }
      indicator = described_class.new(instrument_id: instrument.id, data: symbol_data, context: context)

      expect(indicator.value(:day, 0)).to eq(100.0)
    end

    it 'raises IndexError for invalid offset' do
      expect { subject.value('day', 10) }.to raise_error(IndexError)
    end

    it 'raises KeyError for missing interval' do
      expect { subject.value('5min', 0) }.to raise_error(KeyError)
    end
  end
end
