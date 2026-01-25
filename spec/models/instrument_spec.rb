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

    it 'sets mis_eligible to false by default' do
      instrument = Instrument.new
      expect(instrument.mis_eligible).to be false
    end
  end

  describe 'scopes' do
    describe '.mis_eligible' do
      let!(:eligible_instrument) { create(:instrument, :mis_eligible) }
      let!(:ineligible_instrument) { create(:instrument, mis_eligible: false) }

      it 'returns only MIS eligible instruments' do
        expect(Instrument.mis_eligible).to contain_exactly(eligible_instrument)
      end
    end

    describe '.mis_ineligible' do
      let!(:eligible_instrument) { create(:instrument, :mis_eligible) }
      let!(:ineligible_instrument) { create(:instrument, mis_eligible: false) }

      it 'returns only MIS ineligible instruments' do
        expect(Instrument.mis_ineligible).to contain_exactly(ineligible_instrument)
      end
    end

    describe '.tradeable' do
      let!(:tradeable_instrument) { create(:instrument, :tradeable) }
      let!(:mis_ineligible_instrument) { create(:instrument, mis_eligible: false) }

      it 'returns only active and MIS eligible instruments' do
        expect(Instrument.tradeable).to contain_exactly(tradeable_instrument)
      end
    end
  end

  describe '.available_for_trading' do
    let!(:tradeable_instrument) { create(:instrument, :tradeable) }
    let!(:mis_ineligible_instrument) { create(:instrument, mis_eligible: false) }

    context 'when TRADING_ALL_INSTRUMENTS is not set' do
      before { ENV['TRADING_ALL_INSTRUMENTS'] = nil }

      it 'returns only tradeable instruments (MIS eligible)' do
        expect(Instrument.available_for_trading).to contain_exactly(tradeable_instrument)
      end
    end

    context 'when TRADING_ALL_INSTRUMENTS is "true"' do
      before { ENV['TRADING_ALL_INSTRUMENTS'] = 'true' }
      after { ENV['TRADING_ALL_INSTRUMENTS'] = nil }

      it 'returns all active instruments' do
        expect(Instrument.available_for_trading).to contain_exactly(tradeable_instrument, mis_ineligible_instrument)
      end
    end

    context 'when TRADING_ALL_INSTRUMENTS is any other value' do
      before { ENV['TRADING_ALL_INSTRUMENTS'] = 'false' }
      after { ENV['TRADING_ALL_INSTRUMENTS'] = nil }

      it 'returns only tradeable instruments (MIS eligible)' do
        expect(Instrument.available_for_trading).to contain_exactly(tradeable_instrument)
      end
    end
  end
end
