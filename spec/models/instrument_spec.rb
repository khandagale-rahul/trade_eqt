require 'rails_helper'

RSpec.describe Instrument, type: :model do
  describe 'associations' do
    it { should have_many(:instruments_exchanges).class_name('Instruments::Exchange').dependent(:delete_all) }
    it { should have_many(:instruments_brokers).class_name('Instruments::Broker').dependent(:delete_all) }
    it { should have_many(:historical_candles).class_name('Instruments::HistoricalCandle').dependent(:delete_all) }
  end

  describe 'enums' do
    it { should define_enum_for(:status).with_values(active: 1).with_default(:active) }
  end

  describe 'default values' do
    it 'sets status to active by default' do
      instrument = Instrument.new
      expect(instrument.status).to eq('active')
    end
  end
end
