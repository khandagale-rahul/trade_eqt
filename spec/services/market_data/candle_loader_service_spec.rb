require 'rails_helper'

RSpec.describe MarketData::CandleLoaderService do
  let(:instrument1) { create(:instrument) }
  let(:instrument2) { create(:instrument) }

  describe '.call' do
    context 'with valid dependencies' do
      before do
        # Create historical candles for instrument1 (need at least max_offset + 1 candles)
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

        # Create historical candles for instrument2 (need at least max_offset + 1 candles)
        create(:instruments_historical_candle,
          instrument: instrument2,
          interval: 'day',
          timestamp: 1.day.ago,
          open: 200.0,
          high: 220.0,
          low: 190.0,
          close: 210.0
        )

        create(:instruments_historical_candle,
          instrument: instrument2,
          interval: 'day',
          timestamp: 2.days.ago,
          open: 195.0,
          high: 210.0,
          low: 185.0,
          close: 200.0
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
        # Need at least 2 candles per interval due to minimum offset of 1
        create(:instruments_historical_candle,
          instrument: instrument1,
          interval: 'day',
          timestamp: 1.day.ago,
          open: 100.0, high: 110.0, low: 95.0, close: 105.0
        )

        create(:instruments_historical_candle,
          instrument: instrument1,
          interval: 'day',
          timestamp: 2.days.ago,
          open: 95.0, high: 105.0, low: 90.0, close: 100.0
        )

        create(:instruments_historical_candle,
          instrument: instrument1,
          interval: '5minute',
          timestamp: 1.hour.ago,
          open: 105.0, high: 108.0, low: 103.0, close: 107.0
        )

        create(:instruments_historical_candle,
          instrument: instrument1,
          interval: '5minute',
          timestamp: 2.hours.ago,
          open: 102.0, high: 106.0, low: 101.0, close: 105.0
        )
      end

      it 'loads candles for each interval' do
        dependencies = {
          [ 'close', 'day' ] => 1,
          [ 'close', '5minute' ] => 1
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

    context 'with insufficient candles for offset' do
      before do
        # Create only 1 candle when we need 2 (offset 1 requires 2 candles)
        create(:instruments_historical_candle,
          instrument: instrument1,
          interval: 'day',
          timestamp: 1.day.ago,
          open: 100.0, high: 110.0, low: 95.0, close: 105.0
        )
      end

      it 'skips instruments with insufficient candle data' do
        dependencies = { [ 'close', 'day' ] => 1 }

        result = described_class.call(
          instrument_ids: [ instrument1.id ],
          dependencies: dependencies
        )

        # Instrument should not be included because it only has 1 candle but needs 2
        expect(result[instrument1.id]['day']).to be_nil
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
