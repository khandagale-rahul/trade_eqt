require 'rails_helper'

RSpec.describe TradingEngine::TechnicalIndicators::Ltp do
  let(:instrument) { create(:instrument) }
  let(:candle) { { "close" => 100.0 } }
  let(:data) { { 'day' => [ candle, candle ] } }
  let(:context) { { indicator_cache: {} } }
  let(:redis) { double('redis') }

  subject { described_class.new(instrument_id: instrument.id, data: data, context: context) }

  before do
    allow(TradeEqt).to receive(:redis).and_return(redis)
    allow(redis).to receive(:get)
    allow(redis).to receive(:setex)
  end

  describe '.compute_dependency' do
    it 'sets default close/day dependency' do
      deps = {}
      described_class.compute_dependency('ltp', [], deps)
      expect(deps[[ 'close', 'day' ]]).to eq(1)
    end
  end

  describe '.editor_metadata' do
    it 'returns label, snippet, and documentation' do
      meta = described_class.editor_metadata
      expect(meta[:label]).to eq('ltp')
      expect(meta[:snippet]).to eq('ltp()')
      expect(meta[:documentation]).to be_a(String)
    end
  end

  describe '#value' do
    context 'during active trading session' do
      let(:market_time) { Time.zone.local(2024, 1, 15, 10, 30) } # Monday 10:30 AM

      before do
        travel_to market_time
        allow(redis).to receive(:get).with("is_active_trading_day:#{market_time.beginning_of_day.to_i}").and_return(nil)
        allow(TradingDay).to receive(:active?).and_return(true)
      end

      it 'fetches LTP from Redis when available' do
        allow(redis).to receive(:get).with("ltp:#{instrument.id}").and_return("150.5")

        expect(subject.value).to eq(150.5)
      end

      it 'returns nil when LTP not available in Redis' do
        allow(redis).to receive(:get).with("ltp:#{instrument.id}").and_return(nil)

        expect(subject.value).to be_nil
      end

      it 'caches trading day status for 5 minutes' do
        allow(redis).to receive(:get).with("ltp:#{instrument.id}").and_return("150.5")

        expect(redis).to receive(:setex).with(
          "is_active_trading_day:#{market_time.beginning_of_day.to_i}",
          5.minutes.to_i,
          "true"
        )

        subject.value
      end
    end

    context 'outside trading hours' do
      let(:after_market_time) { Time.zone.local(2024, 1, 15, 16, 0) } # Monday 4:00 PM

      before do
        travel_to after_market_time
        allow(redis).to receive(:get).with("is_active_trading_day:#{after_market_time.beginning_of_day.to_i}").and_return(nil)
        allow(TradingDay).to receive(:active?).and_return(false)
      end

      it 'returns last close price' do
        expect(subject.value).to eq(100.0)
      end

      it 'does not fetch from Redis' do
        expect(redis).not_to receive(:get).with("ltp:#{instrument.id}")

        subject.value
      end

      it 'returns nil (not empty string) when no candle data is available' do
        indicator = described_class.new(instrument_id: instrument.id, data: {}, context: context)
        expect(indicator.value).to be_nil
      end
    end

    context 'on weekend' do
      let(:weekend) { Time.zone.local(2024, 1, 13, 12, 0) } # Saturday

      before do
        travel_to weekend
        allow(redis).to receive(:get).with("is_active_trading_day:#{weekend.beginning_of_day.to_i}").and_return(nil)
        allow(TradingDay).to receive(:active?).and_return(false)
      end

      it 'returns last close price' do
        expect(subject.value).to eq(100.0)
      end
    end

    context 'on holiday' do
      let(:holiday) { Time.zone.local(2024, 1, 26, 12, 0) } # Republic Day
      let!(:trading_day) { create(:trading_day, date: holiday.to_date, active: false, category: :holiday) }

      before do
        travel_to holiday
        allow(redis).to receive(:get).with("is_active_trading_day:#{holiday.beginning_of_day.to_i}").and_return(nil)
      end

      it 'returns last close price' do
        expect(subject.value).to eq(100.0)
      end
    end

    describe 'caching behavior' do
      let(:market_time) { Time.zone.local(2024, 1, 15, 10, 30) }

      before do
        travel_to market_time
        allow(redis).to receive(:get).with("ltp:#{instrument.id}").and_return("150.5")
      end

      it 'uses cached trading day status when available' do
        allow(redis).to receive(:get).with("is_active_trading_day:#{market_time.beginning_of_day.to_i}").and_return("true")

        expect(TradingDay).not_to receive(:active?)
        expect(subject.value).to eq(150.5)
      end

      it 'respects cached false status' do
        allow(redis).to receive(:get).with("is_active_trading_day:#{market_time.beginning_of_day.to_i}").and_return("false")

        expect(TradingDay).not_to receive(:active?)
        expect(subject.value).to eq(100.0)
      end
    end
  end
end
