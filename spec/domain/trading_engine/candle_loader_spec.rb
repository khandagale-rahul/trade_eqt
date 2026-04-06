require 'rails_helper'

RSpec.describe TradingEngine::CandleLoader do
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
        timestamps = candles.map { |c| c["timestamp"] }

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
        # Create only 1 candle when we need 2 (max_offset 2 requires at least 2 candles)
        create(:instruments_historical_candle,
          instrument: instrument1,
          interval: 'day',
          timestamp: 1.day.ago,
          open: 100.0, high: 110.0, low: 95.0, close: 105.0
        )
      end

      it 'skips instruments with insufficient candle data' do
        dependencies = { [ 'close', 'day' ] => 2 }

        result = described_class.call(
          instrument_ids: [ instrument1.id ],
          dependencies: dependencies
        )

        # Instrument should not be included because it only has 1 candle but max_offset requires 2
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

    context 'with large offsets requiring extended lookback' do
      # This tests the EXACT production bug scenario that was fixed:
      # offset 400 with 5-minute interval requires 401 candles
      # Old calculation: (400 + 10) / 75 = 5.47 → 6 days lookback
      # 6 calendar days = ~4 trading days = ~300 candles (INSUFFICIENT)
      # Result: Query returned 0 instruments
      #
      # Fixed: 10 days lookback provides ~600 candles (SUFFICIENT)
      # Result: Query returns 1443/1445 instruments
      it 'loads sufficient data for offset 400 with 5minute interval' do
        # Create 10 days of 5-minute candles (75 candles per day × 10 = 750 candles)
        # This simulates real production data for the bug scenario
        750.times do |i|
          days_back = (i / 75.0).floor
          minutes_in_day = (i % 75) * 5
          timestamp = Time.current.beginning_of_day - days_back.days - minutes_in_day.minutes

          create(:instruments_historical_candle,
            instrument: instrument1,
            interval: '5minute',
            timestamp: timestamp,
            open: 100.0,
            high: 110.0,
            low: 95.0,
            close: 105.0
          )
        end

        dependencies = { [ 'close', '5minute' ] => 400 }

        result = described_class.call(
          instrument_ids: [ instrument1.id ],
          dependencies: dependencies
        )

        # BEFORE FIX: result would be {} (instrument excluded due to insufficient candles)
        # AFTER FIX: Should return 401 candles (offset 400 requires 401 candles: 0 to 400)
        expect(result[instrument1.id]).to be_present
        expect(result[instrument1.id]['5minute']).to be_present
        expect(result[instrument1.id]['5minute'].length).to eq(401)
      end

      it 'optimizes day interval queries with small offset' do
        # Create 3 days of day candles
        3.times do |i|
          create(:instruments_historical_candle,
            instrument: instrument1,
            interval: 'day',
            timestamp: i.days.ago.beginning_of_day,
            open: 100.0,
            high: 110.0,
            low: 95.0,
            close: 105.0
          )
        end

        dependencies = { [ 'close', 'day' ] => 1 }

        # Measure query time to verify optimization (should be < 0.1s per the optimization doc)
        start_time = Time.current
        result = described_class.call(
          instrument_ids: [ instrument1.id ],
          dependencies: dependencies
        )
        duration = Time.current - start_time

        # Verify result is correct
        expect(result[instrument1.id]['day'].length).to eq(2)

        # Verify performance (57x improvement: 4s → 0.07s according to optimization doc)
        # Being conservative with 0.5s threshold since test env may be slower
        expect(duration).to be < 0.5
      end

      it 'skips instruments with insufficient candles for large offset' do
        # Create only 5 days of 5-minute data when 10 days needed
        # 75 candles/day × 5 days = 375 candles (need 401 for offset 400)
        375.times do |i|
          days_back = (i / 75.0).floor
          minutes_in_day = (i % 75) * 5
          timestamp = Time.current.beginning_of_day - days_back.days - minutes_in_day.minutes

          create(:instruments_historical_candle,
            instrument: instrument1,
            interval: '5minute',
            timestamp: timestamp,
            open: 100.0,
            high: 110.0,
            low: 95.0,
            close: 105.0
          )
        end

        dependencies = { [ 'close', '5minute' ] => 400 }

        result = described_class.call(
          instrument_ids: [ instrument1.id ],
          dependencies: dependencies
        )

        # Should exclude instrument because it only has 375 candles but needs 401
        # This is the correct behavior per line 92: next if candles.size < (max_offset + 1)
        # The result hash uses Hash.new { |h, k| h[k] = {} }, so accessing non-existent key returns {}
        expect(result[instrument1.id]['5minute']).to be_nil
      end

      it 'calculates correct lookback for 15minute interval' do
        # offset 50 with 15-minute interval
        # (50 + 10) / 25 candles_per_day = 2.4 → 3 days lookback
        # Need to verify 3 days of data is sufficient for 51 candles

        # Create 3 days of 15-minute candles (25 candles per day × 3 = 75 candles)
        75.times do |i|
          days_back = (i / 25.0).floor
          minutes_in_day = (i % 25) * 15
          timestamp = Time.current.beginning_of_day - days_back.days - minutes_in_day.minutes

          create(:instruments_historical_candle,
            instrument: instrument1,
            interval: '15minute',
            timestamp: timestamp,
            open: 100.0,
            high: 110.0,
            low: 95.0,
            close: 105.0
          )
        end

        dependencies = { [ 'close', '15minute' ] => 50 }

        result = described_class.call(
          instrument_ids: [ instrument1.id ],
          dependencies: dependencies
        )

        # Should return 51 candles (offset 50 requires 51 candles: 0 to 50)
        expect(result[instrument1.id]).to be_present
        expect(result[instrument1.id]['15minute']).to be_present
        expect(result[instrument1.id]['15minute'].length).to eq(51)
      end

      it 'handles multiple instruments with large offsets efficiently' do
        # Test with 2 instruments to verify batch processing
        # Create 10 days of 5-minute candles for each instrument
        [ instrument1, instrument2 ].each do |instrument|
          750.times do |i|
            days_back = (i / 75.0).floor
            minutes_in_day = (i % 75) * 5
            timestamp = Time.current.beginning_of_day - days_back.days - minutes_in_day.minutes

            create(:instruments_historical_candle,
              instrument: instrument,
              interval: '5minute',
              timestamp: timestamp,
              open: 100.0,
              high: 110.0,
              low: 95.0,
              close: 105.0
            )
          end
        end

        dependencies = { [ 'close', '5minute' ] => 400 }

        result = described_class.call(
          instrument_ids: [ instrument1.id, instrument2.id ],
          dependencies: dependencies
        )

        # Both instruments should be present with 401 candles each
        expect(result.keys).to contain_exactly(instrument1.id, instrument2.id)
        expect(result[instrument1.id]['5minute'].length).to eq(401)
        expect(result[instrument2.id]['5minute'].length).to eq(401)
      end
    end
  end
end
