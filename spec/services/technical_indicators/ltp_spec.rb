require 'rails_helper'

RSpec.describe TechnicalIndicators::Ltp do
  let(:instrument) { create(:instrument) }
  let(:candle) { double('candle', close: 100.0) }
  let(:data) { { 'day' => [ candle, candle ] } }
  let(:context) { { indicator_cache: {} } }

  subject { described_class.new(instrument_id: instrument.id, data: data, context: context) }

  describe '#value' do
    context 'during market hours' do
      let(:market_time) { Time.zone.local(2024, 1, 15, 10, 30) } # Monday 10:30 AM

      before do
        allow(Time).to receive(:now).and_return(market_time)
      end

      it 'fetches LTP from Redis' do
        # Stub the private method to use our mock
        allow(subject).to receive(:fetch_ltp_from_redis).and_return(150.5)

        expect(subject.value).to eq(150.5)
      end
    end

    context 'outside market hours' do
      let(:after_market_time) { Time.zone.local(2024, 1, 15, 16, 0) } # Monday 4:00 PM

      before do
        allow(Time).to receive(:now).and_return(after_market_time)
      end

      it 'returns last close price' do
        allow(subject).to receive(:last_close_price).and_return(100.0)

        expect(subject.value).to eq(100.0)
      end
    end

    describe 'market hours detection' do
      it 'considers 10:30 AM on Monday as market hours' do
        market_time = Time.zone.local(2024, 1, 15, 10, 30)
        allow(Time).to receive(:now).and_return(market_time)

        expect(subject.send(:is_market_open?)).to be true
      end

      it 'considers 4:00 PM on Monday as outside market hours' do
        after_market = Time.zone.local(2024, 1, 15, 16, 0)
        allow(Time).to receive(:now).and_return(after_market)

        expect(subject.send(:is_market_open?)).to be false
      end

      it 'considers Saturday as outside market hours' do
        weekend = Time.zone.local(2024, 1, 13, 12, 0)
        allow(Time).to receive(:now).and_return(weekend)

        expect(subject.send(:is_market_open?)).to be false
      end

      it 'considers 8:00 AM on Monday as outside market hours' do
        before_market = Time.zone.local(2024, 1, 15, 8, 0)
        allow(Time).to receive(:now).and_return(before_market)

        expect(subject.send(:is_market_open?)).to be false
      end

      it 'considers 3:31 PM on Monday as outside market hours' do
        after_close = Time.zone.local(2024, 1, 15, 15, 31)
        allow(Time).to receive(:now).and_return(after_close)

        expect(subject.send(:is_market_open?)).to be false
      end
    end
  end
end
