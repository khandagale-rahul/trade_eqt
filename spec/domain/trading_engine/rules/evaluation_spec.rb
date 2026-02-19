require 'rails_helper'

RSpec.describe TradingEngine::Rules::Evaluation do
  let(:instrument1) { create(:instrument) }
  let(:instrument2) { create(:instrument) }
  let(:instrument3) { create(:instrument) }
  let(:instrument_ids) { [ instrument1.id, instrument2.id, instrument3.id ] }

  describe '#call' do
    context 'with valid rules' do
      before do
        # Create candles for instrument1 - close > 100 (need at least 2 candles due to min offset of 1)
        create(:instruments_historical_candle,
          instrument: instrument1,
          interval: 'day',
          timestamp: 1.day.ago,
          open: 95.0, high: 120.0, low: 90.0, close: 110.0
        )
        create(:instruments_historical_candle,
          instrument: instrument1,
          interval: 'day',
          timestamp: 2.days.ago,
          open: 90.0, high: 100.0, low: 85.0, close: 95.0
        )

        # Create candles for instrument2 - close > 100
        create(:instruments_historical_candle,
          instrument: instrument2,
          interval: 'day',
          timestamp: 1.day.ago,
          open: 105.0, high: 130.0, low: 100.0, close: 125.0
        )
        create(:instruments_historical_candle,
          instrument: instrument2,
          interval: 'day',
          timestamp: 2.days.ago,
          open: 100.0, high: 110.0, low: 95.0, close: 105.0
        )

        # Create candles for instrument3 - close < 100
        create(:instruments_historical_candle,
          instrument: instrument3,
          interval: 'day',
          timestamp: 1.day.ago,
          open: 80.0, high: 95.0, low: 75.0, close: 85.0
        )
        create(:instruments_historical_candle,
          instrument: instrument3,
          interval: 'day',
          timestamp: 2.days.ago,
          open: 75.0, high: 85.0, low: 70.0, close: 80.0
        )
      end

      it 'returns instruments that satisfy the rule' do
        service = described_class.new(
          instrument_ids: instrument_ids,
          rules: "close('day', 0) > 100"
        )

        result = service.call

        expect(result).to contain_exactly(instrument1.id, instrument2.id)
      end

      it 'returns empty array when no instruments match' do
        service = described_class.new(
          instrument_ids: instrument_ids,
          rules: "close('day', 0) > 500"
        )

        result = service.call

        expect(result).to be_empty
      end

      it 'handles complex rules with AND operator' do
        service = described_class.new(
          instrument_ids: instrument_ids,
          rules: "close('day', 0) > 100 && close('day', 0) < 120"
        )

        result = service.call

        expect(result).to contain_exactly(instrument1.id)
      end

      it 'handles complex rules with OR operator' do
        service = described_class.new(
          instrument_ids: instrument_ids,
          rules: "close('day', 0) > 120 || close('day', 0) < 90"
        )

        result = service.call

        expect(result).to contain_exactly(instrument2.id, instrument3.id)
      end
    end

    context 'with missing candle data' do
      it 'skips instruments with missing data' do
        # Only create candles for instrument1 (need at least 2 due to min offset of 1)
        create(:instruments_historical_candle,
          instrument: instrument1,
          interval: 'day',
          timestamp: 1.day.ago,
          open: 95.0, high: 120.0, low: 90.0, close: 110.0
        )
        create(:instruments_historical_candle,
          instrument: instrument1,
          interval: 'day',
          timestamp: 2.days.ago,
          open: 90.0, high: 100.0, low: 85.0, close: 95.0
        )

        service = described_class.new(
          instrument_ids: instrument_ids,
          rules: "close('day', 0) > 100"
        )

        result = service.call

        expect(result).to contain_exactly(instrument1.id)
      end
    end
  end
end
