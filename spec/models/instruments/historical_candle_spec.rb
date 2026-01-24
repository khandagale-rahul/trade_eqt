require 'rails_helper'

RSpec.describe Instruments::HistoricalCandle, type: :model do
  describe 'associations' do
    it { should belong_to(:instrument) }
  end

  describe 'enums' do
    it do
      should define_enum_for(:interval)
        .with_values(
          minute: 1,
          '3minute': 2,
          '5minute': 3,
          '10minute': 4,
          '15minute': 5,
          '30minute': 6,
          '60minute': 7,
          day: 8
        )
        .with_prefix(:interval)
    end
  end

  describe 'validations' do
    it { should validate_presence_of(:open) }
    it { should validate_presence_of(:high) }
    it { should validate_presence_of(:low) }
    it { should validate_presence_of(:close) }
    it { should validate_presence_of(:timestamp) }
    it { should validate_presence_of(:volume) }
  end

  describe 'creating historical candles' do
    let(:instrument) { create(:instrument) }

    it 'can create with valid OHLCV data' do
      candle = Instruments::HistoricalCandle.create(
        instrument: instrument,
        interval: :minute,
        open: 100.50,
        high: 102.00,
        low: 99.75,
        close: 101.25,
        volume: 10000,
        timestamp: Time.current
      )

      expect(candle).to be_valid
      expect(candle.interval).to eq('minute')
      expect(candle.open).to eq(100.50)
      expect(candle.high).to eq(102.00)
      expect(candle.low).to eq(99.75)
      expect(candle.close).to eq(101.25)
      expect(candle.volume).to eq(10000)
    end

    it 'supports various interval types' do
      intervals = [ :minute, :'3minute', :'5minute', :'10minute', :'15minute', :'30minute', :'60minute', :day ]

      intervals.each do |interval_type|
        candle = Instruments::HistoricalCandle.create(
          instrument: instrument,
          interval: interval_type,
          open: 100,
          high: 100,
          low: 100,
          close: 100,
          volume: 1000,
          timestamp: Time.current
        )

        expect(candle).to be_valid
        expect(candle.interval).to eq(interval_type.to_s)
      end
    end
  end
end
