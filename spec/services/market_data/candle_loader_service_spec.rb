require 'rails_helper'

RSpec.describe MarketData::CandleLoaderService do
  let(:instrument1) { create(:instrument) }
  let(:instrument2) { create(:instrument) }

  describe '.call' do
    context 'with valid dependencies' do
      before do
        # Create historical candles for instrument1
        create(:instruments_historical_candle,
          instrument: instrument1,
          interval: 'day',
          timestamp: 1.day.ago,
          open: 100.0,
          high: 110.0,
          low: 95.0,
          close: 105.0
        )

        create(:instruments_historical_candle,
          instrument: instrument1,
          interval: 'day',
          timestamp: 2.days.ago,
          open: 95.0,
          high: 105.0,
          low: 90.0,
          close: 100.0
        )

        # Create historical candles for instrument2
        create(:instruments_historical_candle,
          instrument: instrument2,
          interval: 'day',
          timestamp: 1.day.ago,
          open: 200.0,
          high: 220.0,
          low: 190.0,
          close: 210.0
        )
      end

      it 'loads candle data for multiple instruments' do
        dependencies = { [ 'close', 'day' ] => 1 }

        result = described_class.call(
          instrument_ids: [ instrument1.id, instrument2.id ],
          dependencies: dependencies
        )

        expect(result.keys).to contain_exactly(instrument1.id, instrument2.id)
      end

      it 'groups candles by interval' do
        dependencies = { [ 'close', 'day' ] => 1 }

        result = described_class.call(
          instrument_ids: [ instrument1.id ],
          dependencies: dependencies
        )

        expect(result[instrument1.id].keys).to include('day')
      end

      it 'limits candles by max offset' do
        dependencies = { [ 'close', 'day' ] => 1 }

        result = described_class.call(
          instrument_ids: [ instrument1.id ],
          dependencies: dependencies
        )

        expect(result[instrument1.id]['day'].length).to be <= 2
      end

      it 'orders candles by timestamp descending' do
        dependencies = { [ 'close', 'day' ] => 1 }

        result = described_class.call(
          instrument_ids: [ instrument1.id ],
          dependencies: dependencies
        )

        candles = result[instrument1.id]['day']
        timestamps = candles.map(&:timestamp)

        expect(timestamps).to eq(timestamps.sort.reverse)
      end
    end

    context 'with multiple intervals' do
      before do
        create(:instruments_historical_candle,
          instrument: instrument1,
          interval: 'day',
          timestamp: 1.day.ago,
          open: 100.0, high: 110.0, low: 95.0, close: 105.0
        )

        create(:instruments_historical_candle,
          instrument: instrument1,
          interval: '5minute',
          timestamp: 1.hour.ago,
          open: 105.0, high: 108.0, low: 103.0, close: 107.0
        )
      end

      it 'loads candles for each interval' do
        dependencies = {
          [ 'close', 'day' ] => 1,
          [ 'close', '5minute' ] => 0
        }

        result = described_class.call(
          instrument_ids: [ instrument1.id ],
          dependencies: dependencies
        )

        expect(result[instrument1.id].keys).to contain_exactly('day', '5minute')
      end
    end

    context 'with no matching candles' do
      it 'does not include instrument in result' do
        dependencies = { [ 'close', 'day' ] => 1 }

        result = described_class.call(
          instrument_ids: [ instrument1.id ],
          dependencies: dependencies
        )

        # When no candles exist, the instrument won't be in the result
        expect(result.key?(instrument1.id)).to be false
      end
    end

    context 'with empty instrument_ids' do
      it 'returns empty hash' do
        dependencies = { [ 'close', 'day' ] => 1 }

        result = described_class.call(
          instrument_ids: [],
          dependencies: dependencies
        )

        expect(result).to eq({})
      end
    end

    context 'with empty dependencies' do
      it 'returns empty hash' do
        result = described_class.call(
          instrument_ids: [ instrument1.id ],
          dependencies: {}
        )

        expect(result).to eq({})
      end
    end
  end
end
