require 'rails_helper'

RSpec.describe TradingEngine::RedisCandleLoader do
  let(:instrument1) { create(:instrument) }
  let(:instrument2) { create(:instrument) }
  let(:redis_mock)  { instance_double(Redis) }

  before do
    allow(TradeEqt).to receive(:redis).and_return(redis_mock)
  end

  # Mock pipelined to call the block (so command expectations fire) and return the given results array
  def stub_pipelined(*results)
    allow(redis_mock).to receive(:pipelined) do |&block|
      block.call(redis_mock)
      results
    end
  end

  describe '.call' do
    let(:ts1) { Time.zone.local(2024, 3, 1, 9, 15, 0).to_i }
    let(:ts2) { ts1 - 300 }

    let(:member1) { JSON.generate({ "o" => 100.0, "h" => 110.0, "l" => 98.0, "c" => 105.0 }) }
    let(:member2) { JSON.generate({ "o" => 95.0,  "h" => 102.0, "l" => 93.0, "c" => 100.0 }) }

    context 'with sufficient candles in Redis' do
      let(:entries) { [ [ member1, ts1.to_f ], [ member2, ts2.to_f ] ] }

      before do
        stub_pipelined(entries, entries)  # two instruments
        allow(redis_mock).to receive(:zrevrange)
          .with("candles:day:#{instrument1.id}", 0, 1, with_scores: true).and_return(entries)
        allow(redis_mock).to receive(:zrevrange)
          .with("candles:day:#{instrument2.id}", 0, 1, with_scores: true).and_return(entries)
      end

      let(:dependencies) { { [ "close", "day" ] => 1 } }

      it 'returns data for all instruments with sufficient candles' do
        result = described_class.call(
          instrument_ids: [ instrument1.id, instrument2.id ],
          dependencies: dependencies
        )

        expect(result.keys).to contain_exactly(instrument1.id, instrument2.id)
      end

      it 'groups candles by interval' do
        result = described_class.call(
          instrument_ids: [ instrument1.id, instrument2.id ],
          dependencies: dependencies
        )

        expect(result[instrument1.id].keys).to include("day")
      end

      it 'returns BigDecimal OHLC values' do
        result = described_class.call(
          instrument_ids: [ instrument1.id, instrument2.id ],
          dependencies: dependencies
        )

        candle = result[instrument1.id]["day"].first
        expect(candle["open"]).to  be_a(BigDecimal)
        expect(candle["high"]).to  be_a(BigDecimal)
        expect(candle["low"]).to   be_a(BigDecimal)
        expect(candle["close"]).to be_a(BigDecimal)
      end

      it 'returns Time timestamps' do
        result = described_class.call(
          instrument_ids: [ instrument1.id, instrument2.id ],
          dependencies: dependencies
        )

        candle = result[instrument1.id]["day"].first
        expect(candle["timestamp"]).to be_a(ActiveSupport::TimeWithZone)
      end

      it 'returns candles in descending timestamp order (newest first)' do
        result = described_class.call(
          instrument_ids: [ instrument1.id, instrument2.id ],
          dependencies: dependencies
        )

        timestamps = result[instrument1.id]["day"].map { |c| c["timestamp"] }
        expect(timestamps).to eq(timestamps.sort.reverse)
      end

      it 'parses OHLC values correctly' do
        result = described_class.call(
          instrument_ids: [ instrument1.id, instrument2.id ],
          dependencies: dependencies
        )

        candle = result[instrument1.id]["day"].first
        expect(candle["open"]).to  eq(BigDecimal("100.0"))
        expect(candle["high"]).to  eq(BigDecimal("110.0"))
        expect(candle["low"]).to   eq(BigDecimal("98.0"))
        expect(candle["close"]).to eq(BigDecimal("105.0"))
      end

      it 'uses one pipelined call per interval' do
        expect(redis_mock).to receive(:pipelined).once

        described_class.call(
          instrument_ids: [ instrument1.id, instrument2.id ],
          dependencies: dependencies
        )
      end
    end

    context 'with insufficient candles in Redis' do
      let(:only_one_entry) { [ [ member1, ts1.to_f ] ] }

      before do
        stub_pipelined(only_one_entry)
        allow(redis_mock).to receive(:zrevrange)
          .with("candles:day:#{instrument1.id}", 0, 1, with_scores: true)
          .and_return(only_one_entry)
      end

      it 'excludes the instrument from the result (needs 2, has 1)' do
        dependencies = { [ "close", "day" ] => 1 }

        result = described_class.call(
          instrument_ids: [ instrument1.id ],
          dependencies: dependencies
        )

        expect(result.key?(instrument1.id)).to be false
      end
    end

    context 'with empty Redis results' do
      before do
        stub_pipelined([])
        allow(redis_mock).to receive(:zrevrange).and_return([])
      end

      it 'returns empty hash' do
        dependencies = { [ "close", "day" ] => 1 }

        result = described_class.call(
          instrument_ids: [ instrument1.id ],
          dependencies: dependencies
        )

        expect(result).to eq({})
      end
    end

    context 'with multiple intervals' do
      let(:entries) { [ [ member1, ts1.to_f ], [ member2, ts2.to_f ] ] }

      before do
        allow(redis_mock).to receive(:pipelined) do |&block|
          block.call(redis_mock)
          [ entries, entries ]  # one result per instrument, called per interval
        end
        allow(redis_mock).to receive(:zrevrange)
          .with("candles:day:#{instrument1.id}", 0, 1, with_scores: true).and_return(entries)
        allow(redis_mock).to receive(:zrevrange)
          .with("candles:5minute:#{instrument1.id}", 0, 1, with_scores: true).and_return(entries)
      end

      it 'loads candles for each interval with one pipelined call per interval' do
        dependencies = {
          [ "close", "day" ] => 1,
          [ "close", "5minute" ] => 1
        }

        expect(redis_mock).to receive(:pipelined).twice

        result = described_class.call(
          instrument_ids: [ instrument1.id ],
          dependencies: dependencies
        )

        expect(result[instrument1.id].keys).to contain_exactly("day", "5minute")
      end
    end

    context 'with empty instrument_ids' do
      it 'returns empty hash without hitting Redis' do
        expect(redis_mock).not_to receive(:pipelined)

        result = described_class.call(
          instrument_ids: [],
          dependencies: { [ "close", "day" ] => 1 }
        )

        expect(result).to eq({})
      end
    end

    context 'with empty dependencies' do
      it 'returns empty hash without hitting Redis' do
        expect(redis_mock).not_to receive(:pipelined)

        result = described_class.call(
          instrument_ids: [ instrument1.id ],
          dependencies: {}
        )

        expect(result).to eq({})
      end
    end

    context 'when max_offset exceeds MAX_CACHED_CANDLES' do
      it 'skips that interval entirely' do
        dependencies = { [ "close", "day" ] => described_class::MAX_CACHED_CANDLES }

        expect(redis_mock).not_to receive(:pipelined)

        described_class.call(
          instrument_ids: [ instrument1.id ],
          dependencies: dependencies
        )
      end
    end
  end
end
